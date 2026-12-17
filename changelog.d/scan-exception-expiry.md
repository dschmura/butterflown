### Changed

- The image scan no longer ignores CVE-2026-33210: Ruby 4.0.10's bundled json has the fix. An accepted finding in `.trivyignore` now needs an `exp:` date, and the scan reports it again once the date passes.
