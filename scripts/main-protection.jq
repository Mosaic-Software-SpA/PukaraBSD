# SPDX-License-Identifier: ISC
#
# Copyright (c) 2026 Mosaic Software SpA
#
# Permission to use, copy, modify, and distribute this software for any
# purpose with or without fee is hereby granted, provided that the above
# copyright notice and this permission notice appear in all copies.
#
# THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES
# WITH REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF
# MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR
# ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES
# WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN
# ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF
# OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.
#
# Turns the host's description of a protected branch, the reply to
#     GET /repos/OWNER/REPO/branches/BRANCH/protection
# into the body of the request that sets it,
#     PUT /repos/OWNER/REPO/branches/BRANCH/protection
# with two changes (decision BQ, docs/plans/23-build-release.md):
#   - review by a code owner is required;
#   - only the team named in $team may push.
# Every other setting is carried over as it is.
#
# The PUT replaces the whole protection, so anything left out of its body
# is switched off. For that reason this filter stops with an error, and
# prints no body, when the description holds something it does not know
# how to carry: an unknown setting, or required status checks.
#
# Use:
#     jq --arg team maintainers -f scripts/main-protection.jq before.json

def known($where; $names):
	(keys - $names) as $extra
	| if ($extra | length) > 0
	  then error("\($where): settings this filter cannot carry: \($extra | join(", "))")
	  else . end;

def enabled($name): (.[$name].enabled // false);

def names: {
	users: [.users[]?.login],
	teams: [.teams[]?.slug],
	apps: [.apps[]?.slug]
};

if ($team | test("^[a-z0-9][a-z0-9_-]*$") | not) then
	error("the team is given by its slug: lower-case letters, digits, - and _")
else . end
| known("protection"; [
	"url", "required_status_checks", "enforce_admins",
	"required_pull_request_reviews", "restrictions",
	"required_linear_history", "allow_force_pushes", "allow_deletions",
	"block_creations", "required_conversation_resolution", "lock_branch",
	"allow_fork_syncing", "required_signatures"])
| if .required_status_checks != null then
	error("required status checks are set; this filter does not carry them")
  else . end
| if .required_pull_request_reviews == null then
	error("the branch does not require pull requests; nothing to add code owners to")
  else . end
| (.required_pull_request_reviews
   | known("required_pull_request_reviews"; [
	"url", "dismissal_restrictions", "dismiss_stale_reviews",
	"require_code_owner_reviews", "required_approving_review_count",
	"require_last_push_approval", "bypass_pull_request_allowances"])) as $r
| {
	required_status_checks: null,
	enforce_admins: enabled("enforce_admins"),
	required_pull_request_reviews: ({
		dismiss_stale_reviews: ($r.dismiss_stale_reviews // false),
		require_code_owner_reviews: true,
		required_approving_review_count: ($r.required_approving_review_count // 1),
		require_last_push_approval: ($r.require_last_push_approval // false),
		dismissal_restrictions:
			(if $r.dismissal_restrictions then $r.dismissal_restrictions | names else {} end)
	} + (if $r.bypass_pull_request_allowances
	     then {bypass_pull_request_allowances: ($r.bypass_pull_request_allowances | names)}
	     else {} end)),
	restrictions: {users: [], teams: [$team], apps: []},
	required_linear_history: enabled("required_linear_history"),
	allow_force_pushes: enabled("allow_force_pushes"),
	allow_deletions: enabled("allow_deletions"),
	block_creations: enabled("block_creations"),
	required_conversation_resolution: enabled("required_conversation_resolution"),
	lock_branch: enabled("lock_branch"),
	allow_fork_syncing: enabled("allow_fork_syncing")
}
