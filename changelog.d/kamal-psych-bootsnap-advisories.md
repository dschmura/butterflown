### Security

- Kamal 2.13 fixes a proxy that slow connections could knock offline. After updating, run `bin/kamal proxy reboot` once on each server; until then `kamal deploy` stops. An accessory's `port:` now needs an address, such as `"127.0.0.1:5432:5432"`.
- Psych 5.5.5 and Bootsnap 1.27.1 fix published security advisories.
