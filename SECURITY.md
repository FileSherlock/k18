# Security

## Reporting a vulnerability

Not in a public issue, pull request or discussion: use
[GitHub's private vulnerability reporting](https://github.com/k18labs/k18/security/advisories/new).
Give the revision, the impact and how to reproduce it; no real credentials or other
people's data. If the form is unavailable, ask a repository owner privately for a
secure route.

Maintainers acknowledge privately, keep the reporter informed, agree a fix and a
disclosure date with them, and publish a GitHub Security Advisory once fixed unless
both agree another timeline is safer.

## Credits

- [dstroy0](https://github.com/dstroy0): audit of `src/`, 20 findings with fixes
  ([issue 1](https://github.com/k18labs/k18/issues/1)). Fixes in c4d4032 and a2d8893; the rest are answered in the issue.
- Reddit user [datkenny](https://www.reddit.com/user/datkenny/): review aimed at the
  private key ([report](https://pastebin.com/izRBKd02)). Found no key disclosure; noted
  that `oohold` relies on `drain`'s frame limit to bound its copy.
- [Patrick O'Reilly](https://github.com/ohohoreilly): further review aimed at the
  private key.
- [Boltthecat19](https://github.com/Boltthecat19): review aimed at the private key
  ([issue 2](https://github.com/k18labs/k18/issues/2)). Found no key disclosure;
  noted that a response index past the table would send memory beyond it (nothing
  stores one). Its probe of a client that does not read led to a9c37d5: such a client
  is served again when it reads, where it waited for a timer.
- And thank you to everyone else who tried to get the key out.
