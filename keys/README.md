# Release signing keys

`allowed_signers` lists the **public** key(s) that sign `SHA256SUMS` of every release (OpenSSH signatures,
`ssh-keygen -Y`, namespace `dentalos-server-setup`, identity `releases@dentalos-server-setup`).

- The private key is held by the maintainer only, offline. It is never in this repository, in a release or in an image.
- Trust: compare the fingerprint of the key in `allowed_signers` with the one published through an independent
  channel (see `docs/installation.md`). A mismatch means: do not install.
- Rotation / revocation: a new key is added here with an announcement in `CHANGELOG.md`; a retired or revoked key
  is removed and listed in `SECURITY.md`. An older release is verified with `keys/allowed_signers` of its own tag.
- 2026-12-30: the key of 2026-12-12 (`SHA256:l15z2yB2…dP6M`, passphrase lost, no compromise) was replaced by
  `SHA256:+E2n4CISCn6ykDE225hVYouU7kqIUV9w6Lf4tUSIloQ`, which signs every release from 1.0.0 onwards.
