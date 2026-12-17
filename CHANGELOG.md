# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- `make up`, `make down`, `make status`, `make trust`, `make untrust`,
  `make trust-status` and `make help` (the default goal). `make up` is safe to
  rerun: it starts only stopped VMs, bounds every `multipass exec`, checks
  guest clocks, converges and validates.
### Changed
### Deprecated
### Removed
### Fixed
- The Ansible bootstrap role sent its writes to vault-1; after a restart any
  node can be active and a standby answers a write with 307. It now asks
  `sys/leader` for the active node first.
- Scripts that read infra outputs initialise `terraform/infra` when
  `.terraform/providers` is missing (a disk cleanup left it empty and
  `make ansible-converge` stopped at "Required plugins are not installed").
### Security
