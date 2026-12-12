# Release signing keys

`allowed_signers` lists the **public** key(s) that sign `SHA256SUMS` of every release (OpenSSH signatures,
`ssh-keygen -Y`, namespace `dentalos-server-setup`, identity `releases@dentalos-server-setup`).

- The private key is held by the maintainer only, offline. It is never in this repository, in a release or in an image.
- Trust: compare the fingerprint of the key in `allowed_signers` with the one published through an independent
  channel (see `docs/installation.md`). A mismatch means: do not install.
- Rotation / revocation: a new key is added here with a signed announcement in `CHANGELOG.md`; a revoked key is
  removed and listed in `SECURITY.md`.
