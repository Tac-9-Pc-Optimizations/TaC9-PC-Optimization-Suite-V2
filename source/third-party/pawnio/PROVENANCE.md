# PawnIO CPU Sensor Support

Official, unmodified signed PawnIO 2.2.0 installer. Installation is optional and requires explicit confirmation inside PC Health Center. It is not run by the downloader, at suite startup, or during smoke tests.

- Publisher: namazso.eu / namazso
- Official site and license information: https://pawnio.eu/
- Release: https://github.com/namazso/PawnIO.Setup/releases/tag/2.2.0
- Download: https://github.com/namazso/PawnIO.Setup/releases/download/2.2.0/PawnIO_setup.exe
- SHA256: `1F519A22E47187F70A1379A48CA604981C4FCF694F4E65B734AAA74A9FBA3032`
- Size: 3410960 bytes
- Signature verified with Windows Authenticode on 2026-09-07. The suite additionally verifies the pinned hash and valid publisher before execution.
- Redistribution guidance: https://github.com/namazso/PawnIO.Modules/wiki/Using-PawnIO-Modules

The official installer is redistributed as permitted by the author's guidance. No standalone driver, unsigned variant, or modified installer is supplied. The installer retains the author's embedded license material. PawnIO is separate software, not authored by TaC9.

This component provides privileged hardware access for the bundled LibreHardwareMonitor provider. Hardware/firmware support varies. No Windows security, BIOS, virtualization, fan-control, or voltage settings are changed by TaC9 sensor setup. Keep security protections enabled if Windows blocks access. Installation can require a restart; reopen TaC9 afterward because the provider caches driver availability for the process lifetime.
