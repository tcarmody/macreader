# Composer — Architectural Plan

Composer's plan lives in Composer's repo, not here:
[COMPOSER_ARCHITECTURE.md](https://github.com/tcarmody/composer/blob/main/COMPOSER_ARCHITECTURE.md)
(`../composer/COMPOSER_ARCHITECTURE.md` beside this checkout). This repo kept a copy until it
drifted; Composer's is the one that's maintained.

What DataPoints sends Composer is the ingest contract in
[datapoints-common](https://github.com/tcarmody/datapoints-common) (`dpcommon.ingest`), built by
`backend/composer_client.py`.
