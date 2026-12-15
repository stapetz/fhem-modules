package main;

use strict;
use warnings;
use JSON qw(decode_json encode_json);
use HttpUtils;
use Scalar::Util qw(refaddr);

our (%attr, %defs, $readingFnAttributes);
our $SolaxDirect_VERSION = '1.0.2-dev';

my $SOLAX_DIRECT_DEFAULT_HOST = '11.11.11.1';
my $SOLAX_DIRECT_DEFAULT_PORT = 80;
my $SOLAX_DIRECT_DEFAULT_INTERVAL = 60;
my %SOLAX_DIRECT_DATA_INDEX = (
    pv_pv1_current          => 0,
    pv_pv2_current          => 1,
    pv_pv1_voltage          => 2,
    pv_pv2_voltage          => 3,
    grid_output_current     => 4,
    grid_network_voltage    => 5,
    grid_power              => 6,
    inverter_yield_today    => 8,
    inverter_yield_month    => 9,
    grid_feed_in_power      => 10,
    pv_pv1_power            => 11,
    pv_pv2_power            => 12,
    battery_voltage         => 13,
    battery_charge          => 14,
    battery_power           => 15,
    battery_temperature     => 16,
    battery_remain_capacity => 17,
    battery_yield_total     => 19,
    grid_exported           => 41,
    grid_imported           => 42,
    grid_frequency          => 50,
);

sub SolaxDirect_Initialize($);
sub SolaxDirect_Define($$);
sub SolaxDirect_Attr(@);
sub SolaxDirect_Undef($$);
sub SolaxDirect_Get($@);
sub SolaxDirect_FetchDataFromInverter($);
sub SolaxDirect_FetchDataFromInverterResponse($$$);

sub SolaxDirect_Initialize($) {
    my ($hash) = @_;

    $hash->{DefFn} = 'SolaxDirect_Define';
    $hash->{UndefFn} = 'SolaxDirect_Undef';
    $hash->{AttrFn} = 'SolaxDirect_Attr';
    $hash->{GetFn} = 'SolaxDirect_Get';
    $hash->{AttrList} = 'disable:0,1 host port interval ' . $readingFnAttributes;
}

sub SolaxDirect_Define($$) {
    my ($hash, $definition) = @_;
    my @args = split /\s+/, $definition;
    my $usage = "Usage: define <name> SolaxDirect <host> [port]";

    return $usage if @args < 3 || @args > 4;

    my $name = $args[0];
    my $host = $args[2];
    my $port = @args == 4 ? $args[3] : $SOLAX_DIRECT_DEFAULT_PORT;
    return 'Invalid host name or IP address' if !SolaxDirect_ValidHost($host);
    return 'Port must be an integer from 1 to 65535'
        if !SolaxDirect_ValidPort($port);

    $attr{$name}{host} = $host;
    $attr{$name}{port} = $port;
    $attr{$name}{interval} = $SOLAX_DIRECT_DEFAULT_INTERVAL
        if !defined $attr{$name}{interval};
    $attr{$name}{room} = 'SolaxDirect' if !defined $attr{$name}{room};

    $hash->{SolaxDirect} = {};
    $hash->{VERSION} = $SolaxDirect_VERSION;
    $hash->{helper}{requestInFlight} = 0;
    readingsSingleUpdate($hash, 'state', 'initialized', 1);
    InternalTimer(time() + 1, 'SolaxDirect_FetchDataFromInverter', $hash, 0);

    return undef;
}

sub SolaxDirect_Get($@) {
    my ($hash, @args) = @_;
    my $name = $args[0];
    return "$name: get needs a command" if @args < 2;
    return "$name: unknown argument $args[1], choose one of json"
        if $args[1] ne 'json';

    my $data = $hash->{SolaxDirect} || {};
    my %json = (
        batteryPower   => $data->{battery_power} // 0,
        batteryPercent => $data->{battery_remain_capacity} // 0,
        powerExported  => $data->{grid_feed_in_power} // 0,
        powerSolar     => $data->{pv_total_power} // 0,
        powerHouse     => $data->{home_power} // 0,
    );
    return encode_json(\%json);
}

sub SolaxDirect_Attr(@) {
    my ($command, $name, $attribute, $value) = @_;

    if ($command eq 'set') {
        return 'Invalid host name or IP address'
            if $attribute eq 'host' && !SolaxDirect_ValidHost($value);
        return 'Port must be an integer from 1 to 65535'
            if $attribute eq 'port' && !SolaxDirect_ValidPort($value);
        return 'Interval must be an integer from 5 to 86400 seconds'
            if $attribute eq 'interval' && !SolaxDirect_ValidInterval($value);
        return 'disable must be 0 or 1'
            if $attribute eq 'disable' && (!defined $value || $value !~ /\A[01]\z/);
    }

    my $hash = $defs{$name};
    return undef if !defined $hash;
    return undef if $attribute !~ /\A(?:host|port|interval|disable)\z/;

    RemoveInternalTimer($hash);
    if ($attribute eq 'disable' && $command eq 'set' && $value eq '1') {
        SolaxDirect_SetState($hash, 'disabled');
        return undef;
    }

    if ($attribute eq 'disable' && ($command eq 'del' || $value eq '0')) {
        SolaxDirect_SetState($hash, 'active');
    }

    my $disabled = AttrVal($name, 'disable', 0);
    $disabled = $command eq 'set' && $value eq '1' if $attribute eq 'disable';
    if (!$disabled) {
        InternalTimer(time() + 1, 'SolaxDirect_FetchDataFromInverter', $hash, 0);
    }

    return undef;
}

sub SolaxDirect_Undef($$) {
    my ($hash) = @_;
    RemoveInternalTimer($hash);
    $hash->{helper}{deleted} = 1;
    return undef;
}

sub SolaxDirect_FetchDataFromInverter($) {
    my ($hash) = @_;
    my $name = $hash->{NAME};
    return if !SolaxDirect_DeviceExists($hash);
    return if AttrVal($name, 'disable', 0);
    return if $hash->{helper}{requestInFlight};

    my $host = AttrVal($name, 'host', $SOLAX_DIRECT_DEFAULT_HOST);
    my $port = AttrVal($name, 'port', $SOLAX_DIRECT_DEFAULT_PORT);
    if (!SolaxDirect_ValidHost($host) || !SolaxDirect_ValidPort($port)) {
        SolaxDirect_SetState($hash, 'error');
        SolaxDirect_ScheduleNextPoll($hash);
        return;
    }

    $hash->{helper}{requestInFlight} = 1;
    SolaxDirect_SetState($hash, 'fetching');
    my $param = {
        url      => "http://$host:$port/api/realTimeData.htm",
        timeout  => 10,
        method   => 'GET',
        header   => "Accept: application/json\r\nContent-Type: application/json",
        hash     => $hash,
        callback => \&SolaxDirect_FetchDataFromInverterResponse,
    };
    HttpUtils_NonblockingGet($param);
    return;
}

sub SolaxDirect_FetchDataFromInverterResponse($$$) {
    my ($param, $error, $response) = @_;
    my $hash = $param->{hash};
    return if !defined $hash;

    my $name = $hash->{NAME};
    $hash->{helper}{requestInFlight} = 0;
    return if !SolaxDirect_DeviceExists($hash);
    return if AttrVal($name, 'disable', 0);

    my $code = $param->{code};
    if ((defined $error && $error ne '')
        || (defined $code && $code !~ /\A2\d\d\z/)) {
        my $message = defined $error ? $error : "HTTP $code";
        $message =~ s/[\r\n\x00]+/ /g;
        $message = substr($message, 0, 200);
        Log3($name, 3, "SolaxDirect ($name): request failed: $message");
        SolaxDirect_SetState($hash, 'error');
        SolaxDirect_ScheduleNextPoll($hash);
        return;
    }

    my $values = SolaxDirect_ParseResponse($response);
    if (!defined $values) {
        Log3($name, 3, "SolaxDirect ($name): invalid inverter response");
        SolaxDirect_SetState($hash, 'error');
        SolaxDirect_ScheduleNextPoll($hash);
        return;
    }

    readingsBeginUpdate($hash);
    for my $reading (sort keys %{$values}) {
        $hash->{SolaxDirect}{$reading} = $values->{$reading};
        readingsBulkUpdate($hash, $reading, $values->{$reading});
    }
    readingsEndUpdate($hash, 1);
    SolaxDirect_SetState($hash, 'OK');
    SolaxDirect_ScheduleNextPoll($hash);
    return;
}

sub SolaxDirect_ParseResponse($) {
    my ($response) = @_;
    return if !defined $response || ref $response;

    my $json = $response;
    my $array_found = $json =~ s{
        ("Data"\s*:\s*\[)
        ([^\]]*)
        (\])
    }{
        my ($prefix, $values, $suffix) = ($1, $2, $3);
        while ($values =~ s/,(?=\s*(?:,|\z))/,0/g) { }
        $prefix . $values . $suffix
    }ex;
    return if !$array_found;

    my $result = eval { decode_json($json) };
    return if $@ || ref $result ne 'HASH';
    return if ref $result->{Data} ne 'ARRAY' || @{$result->{Data}} <= 50;

    my %values;
    for my $reading (keys %SOLAX_DIRECT_DATA_INDEX) {
        my $value = SolaxDirect_ValidNumber(
            $result->{Data}[$SOLAX_DIRECT_DATA_INDEX{$reading}]
        );
        return if !defined $value;
        $values{$reading} = $value;
    }
    $values{pv_total_power} = $values{pv_pv1_power} + $values{pv_pv2_power};
    $values{home_power} = $values{grid_power} - $values{grid_feed_in_power};
    return \%values;
}

sub SolaxDirect_ValidHost($) {
    my ($host) = @_;
    return 0 if !defined $host || ref $host || length($host) > 253;
    return 0 if $host !~ /\A[A-Za-z0-9.-]+\z/;

    my @labels = split /\./, $host;
    return 0 if !@labels;
    for my $label (@labels) {
        return 0 if length($label) < 1 || length($label) > 63;
        return 0 if $label !~ /\A[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?\z/;
    }
    if ($host =~ /\A\d+(?:\.\d+){3}\z/) {
        return 0 if grep { $_ > 255 } split /\./, $host;
    }
    return 1;
}

sub SolaxDirect_ValidPort($) {
    my ($port) = @_;
    return 0 if !defined $port || ref $port || $port !~ /\A\d+\z/;
    return $port >= 1 && $port <= 65535;
}

sub SolaxDirect_ValidInterval($) {
    my ($interval) = @_;
    return 0 if !defined $interval || ref $interval || $interval !~ /\A\d+\z/;
    return $interval >= 5 && $interval <= 86400;
}

sub SolaxDirect_ValidNumber($) {
    my ($value) = @_;
    return 0 if !defined $value;
    return if ref $value || "$value" !~ /\A[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?\z/;
    return 0 + $value;
}

sub SolaxDirect_DeviceExists($) {
    my ($hash) = @_;
    my $name = $hash->{NAME};
    return 0 if !defined $name || !defined $defs{$name};
    return refaddr($defs{$name}) == refaddr($hash);
}

sub SolaxDirect_ScheduleNextPoll($) {
    my ($hash) = @_;
    my $name = $hash->{NAME};
    return if !SolaxDirect_DeviceExists($hash);
    return if AttrVal($name, 'disable', 0);

    my $interval = AttrVal($name, 'interval', $SOLAX_DIRECT_DEFAULT_INTERVAL);
    $interval = $SOLAX_DIRECT_DEFAULT_INTERVAL
        if !SolaxDirect_ValidInterval($interval);
    RemoveInternalTimer($hash);
    InternalTimer(time() + $interval, 'SolaxDirect_FetchDataFromInverter', $hash, 0);
    return;
}

sub SolaxDirect_SetState($$) {
    my ($hash, $state) = @_;
    readingsSingleUpdate($hash, 'state', $state, 1);
    return;
}

1;
