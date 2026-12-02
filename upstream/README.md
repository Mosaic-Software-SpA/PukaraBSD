# The upstream release this tree is built on

PukaraBSD is a patch series over one OpenBSD release (answer 2 of the
[alpha plan](../docs/plans/alpha-pass.md); whether the project keeps this form
is still to be decided). Nothing of OpenBSD's source is stored here. What is
stored is what pins it:

- `release` names the release and the mirror path.
- `openbsd-80-base.pub` and `openbsd-80-pkg.pub` are OpenBSD's signing keys for
  release 8.0, copied from `etc/signify/` of the OpenBSD source at
  `5da2b32c6c`, which reached this machine through the Git mirror and not
  through the download mirror. A download is accepted only if its signature
  verifies under these keys.
- `SHA256.lock` lists the hash of every upstream file a build has used. The
  first verified download of a file adds its line
  (`scripts/alpha/fetch-release.sh`); after that a file whose hash differs is
  refused even if a signature verifies, so a mirror cannot swap one validly
  signed file for another without a visible change to this file.

Replacing the release means replacing all four in one reviewed change.
