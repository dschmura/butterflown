### Changed

- Kamal connects to your servers through net-ssh 8.3, which includes several security fixes. It refuses host keys marked `@revoked`, and very old SSH servers may need `KexAlgorithms +diffie-hellman-group14-sha1` in your SSH config.
