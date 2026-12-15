# SolaxDirect – Dokumentation

SolaxDirect liest Echtzeitwerte eines kompatiblen SolaX-Wechselrichters über
`/api/realTimeData.htm` im lokalen Netzwerk. Die Kommunikation erfolgt direkt
per HTTP, ohne Modbus und ohne Cloud-Dienst.

## Voraussetzungen

- FHEM mit `HttpUtils` und dem Perl-Modul `JSON`
- Ein SolaX-Wechselrichter mit aktivierter lokaler Webschnittstelle
- Netzwerkzugriff des FHEM-Servers auf den Wechselrichter

Das Modul wurde ursprünglich für einen SolaX 3700 entwickelt. Andere Modelle
und Firmwarestände können andere Datenfelder liefern; prüfe die Readings nach
der Einrichtung auf Plausibilität.

## Installation und Definition

Installiere das Modul über die eigene Controls-Datei:

```fhem
update add https://raw.githubusercontent.com/stapetz/fhem-modules/main/controls_solaxdirect.txt
update all https://raw.githubusercontent.com/stapetz/fhem-modules/main/controls_solaxdirect.txt
shutdown restart
```

Lege anschließend das Gerät an. Hostname oder IPv4-Adresse sind erforderlich;
der Port ist optional und standardmäßig `80`:

```fhem
define SolaxLocal SolaxDirect 192.168.178.40
attr SolaxLocal room Energie
```

Der Standardhost der Wechselrichter-Webschnittstelle ist `11.11.11.1`. Die
Definition erwartet jedoch absichtlich eine explizite Adresse, damit kein
unerwartetes Gerät im Netz angesprochen wird.

## Attribute und Polling

- `host`: Hostname oder IPv4-Adresse; muss aus gültigen DNS-Namen-Labels
  bestehen. Der Standardwert nach Löschen des Attributs ist `11.11.11.1`.
- `port`: Ganzzahl von `1` bis `65535`, Standard `80`.
- `interval`: Pollintervall von `5` bis `86400` Sekunden, Standard `60`.
- `disable`: `1` pausiert das Polling; `0` oder Löschen aktiviert es wieder.

Die HTTP-Abfrage ist nicht-blockierend. Fehlerhafte Antworten setzen `state`
auf `error`; der nächste Versuch erfolgt nach dem konfigurierten Intervall.

## Hinweise für bestehende Devices nach dem Update

Vorhandene Definitionen mit `define <Name> SolaxDirect <Host> [Port]` können
bestehen bleiben. Die vorhandenen Readings und die JSON-Schlüssel von
`get <Name> json` bleiben erhalten. Bei üblichen Hostnamen oder IPv4-Adressen,
Ports von `1` bis `65535` und einem ganzzahligen Intervall ab `5` Sekunden ist
keine Änderung an der FHEM-Konfiguration erforderlich.

Prüfe nach dem Update dennoch folgende Sonderfälle:

- Ein `interval` unter `5`, über `86400` oder mit Nachkommastellen wird nicht
  mehr akzeptiert. Setze es auf einen ganzzahligen Wert zwischen `5` und
  `86400` Sekunden.
- `host` muss ein Hostname oder eine IPv4-Adresse sein; URL-Schemata, Pfade,
  Portangaben im Hostfeld und ungültige Adressen werden abgewiesen. Den Port
  separat über `port` konfigurieren.
- Der laufende Status heißt jetzt `fetching` statt `Fetching`. Beim
  Deaktivieren wird `disabled` statt `disable` ausgegeben. Falls `stateFormat`,
  DOIFs, Notify- oder Dashboard-Regeln diese exakten Texte vergleichen, die
  Vergleiche entsprechend anpassen.

Nach dem Update den Gerätestatus und die Readings mit `list <Name>` prüfen.

## Readings

Das Modul aktualisiert die Readings atomar. Dazu gehören:

- PV: `pv_pv1_current`, `pv_pv2_current`, `pv_pv1_voltage`,
  `pv_pv2_voltage`, `pv_pv1_power`, `pv_pv2_power`, `pv_total_power`
- Netz: `grid_output_current`, `grid_network_voltage`, `grid_power`,
  `grid_feed_in_power`, `grid_frequency`, `grid_exported`, `grid_imported`
- Batterie: `battery_voltage`, `battery_charge`, `battery_power`,
  `battery_temperature`, `battery_remain_capacity`, `battery_yield_total`
- Ertrag und Hausleistung: `inverter_yield_today`, `inverter_yield_month`,
  `home_power`

`home_power` wird wie in der ursprünglichen Implementierung als
`grid_power - grid_feed_in_power` berechnet. Werte außerhalb des erwarteten
Datenformats werden verworfen und nicht als Readings übernommen.

## JSON-Ausgabe

Für bestehende Verbraucher bleibt der Befehl `get` mit `json` erhalten:

```fhem
get SolaxLocal json
```

Er liefert die Schlüssel `batteryPower`, `batteryPercent`, `powerExported`,
`powerSolar` und `powerHouse` als JSON-Objekt.

## Netzwerk und Sicherheit

Die Wechselrichter-Schnittstelle verwendet unverschlüsseltes HTTP. Beschränke
den Zugriff auf das lokale Netzwerk und veröffentliche den Wechselrichter-Port
nicht direkt im Internet. Zugangsdaten werden vom Modul nicht benötigt.

## Herkunft

Die ursprüngliche Moduldatei und Beschreibung stammen aus
[stapetz/solax](https://github.com/stapetz/solax) und der dazugehörigen
[Modulbeschreibung](https://github.com/GitHobi/solax/wiki/74_SolaxDirect.pm-module-description).
