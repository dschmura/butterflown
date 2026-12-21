### Changed

- The deploy steps now live in `.github/workflows/deploy-to.yml`, which `deploy.yml` calls once per destination; a fork with custom deploy steps moves them into `deploy-to.yml`, and a secret it reads is declared there and passed by name in `deploy.yml`.
