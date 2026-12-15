# SolaxDirect für FHEM

SolaxDirect liest Messwerte kompatibler SolaX-Wechselrichter über deren lokale
HTTP-Schnittstelle. Es benötigt weder Modbus noch einen Cloud-Zugang.

## Installation

In FHEM einmalig folgende Controls-Datei registrieren:

```fhem
update add https://raw.githubusercontent.com/stapetz/fhem-modules/main/controls_solaxdirect.txt
```

Danach ein FHEM-Update ausführen. Die ausführliche Einrichtung steht in der
[Dokumentation](DOKUMENTATION.md).

## Dokumentation

- [Installation, Attribute und Readings](DOKUMENTATION.md)
- [Projektübersicht](../../README.md)
- [SolaxDirect-Controls](../../controls_solaxdirect.txt)

## Modul

Die Moduldatei ist [`FHEM/74_SolaxDirect.pm`](../../FHEM/74_SolaxDirect.pm).
