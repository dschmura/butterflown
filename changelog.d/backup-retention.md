### Fixed

- A blank `BACKUP_RETENTION_DAYS` now keeps backups 30 days instead of deleting every earlier one.
- A `BACKUP_RETENTION_DAYS` that isn't a whole number of days, 1 or more, no longer deletes earlier backups. If yours is `0`, backups now pile up until you set a number; each run and `backup:status` say so.
