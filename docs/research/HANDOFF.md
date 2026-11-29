# nouveauBSD research handoff

The user paused research and requested this handoff. Do not resume unless
requested.

## Outstanding request

Search the entire OpenBSD mailing-list history, including material missed
because of rate limiting, for security problems, missteps, discussions and
fixes. Each saved mailing-list finding must link to the original individual
message; always link original sources for findings. The upstream index is
<https://www.openbsd.org/mail.html>.

Respect archive servers: use sequential, conservative direct requests, check
applicable robots and terms, honor rate limits and `Retry-After`, and back off
or stop on errors. No month or year has been exhaustively reviewed.

## Research and limitations

- [Mailing-list lessons](openbsd-mailing-list-lessons.md) contain a preliminary
  sample, largely indexed excerpts, and explicitly describe known limitations.
  Findings include the CVS server, reference-count tracing and MPLS cases;
  the last uses an oss-security message, not an OpenBSD project list.
- Direct fetches of OpenBSD and archive hosts failed on DNS. Playwright
  navigation to `https://marc.info/robots.txt` was blocked by the client.
  Search-index excerpts can be incomplete or stale. Some previous parallel
  searches were rate-limited; several were retried sequentially, but not every
  missed page was recovered.
- A semaphore finding was removed from the mailing-list document because no
  original list message was located. Commit-only evidence:
  <https://github.com/openbsd/src/commit/1957873d2063db11dab780eca75b5e629d1e838d>.
- Some older findings in [OpenBSD lessons](openbsd-lessons.md) and
  [NetBSD lessons](netbsd-lessons.md) use bare commit hashes instead of direct
  links and may be overstated. A patch to add links was interrupted and was not
  applied. Distinguish commits from mailing-list evidence and never invent
  archive-message links.
- Several sampled cases remain proposals or reports whose final fix is
  unverified, notably the `umb(4)` offset report and the vmd re-exec proposal.

## Next steps when authorized

1. Obtain authorized archive access or a permitted local archival dataset;
   track exact archives, dates, pages and gaps. If unavailable, report the
   blocker rather than claiming exhaustive coverage.
2. Research incrementally and respectfully. Save findings with original message
   links, verified fix links where available, and precise uncertainty.
3. Update relevant plans and suggestions where evidence warrants it, validate
   documentation and publish as appropriate.
