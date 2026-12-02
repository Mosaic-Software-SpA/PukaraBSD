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
# One setting is refused although the request could carry it: an App on the
# list of those who may bypass pull requests. Whoever is on that list needs
# no pull request and so no review, which leaves the push restriction as the
# only thing between that App and the branch. Decision BQ wants each of the
# two settings to hold alone. People and teams on the list are carried: the
# decision is about Apps, and the maintainer goes around the review by the
# administrator's right in any case. The App is not dropped from the list
# either, because that would change a setting nobody asked to change: the
# filter stops, and the list is corrected on the host first.
#
# The PUT replaces the whole protection, so anything left out of its body
# is switched off. For that reason this filter stops with an error, and
# prints no body, when the description holds something it does not know
# how to carry: an unknown setting, required status checks, or required
# signed commits (the request has no field for those).
#
# It also stops when a setting it does carry is absent or is not of the
# expected kind. It never fills in "off" for something it could not read:
# for most of these settings "off" is the weaker value.
#
# Use:
#     jq --arg team maintainers -f scripts/main-protection.jq before.json

def known($where; $names):
	(keys - $names) as $extra
	| if ($extra | length) > 0
	  then error("\($where): settings this filter cannot carry: \($extra | join(", "))")
	  else . end;

def enabled($name):
	if (.[$name] | type) == "object" and (.[$name].enabled | type) == "boolean"
	then .[$name].enabled
	else error("\($name): expected an object whose \"enabled\" is true or false")
	end;

def flag($name):
	if (.[$name] | type) == "boolean" then .[$name]
	else error("required_pull_request_reviews.\($name): expected true or false")
	end;

def count($name):
	if (.[$name] | type) == "number" and .[$name] >= 0 and .[$name] <= 6
	   and (.[$name] | floor) == .[$name]
	then .[$name]
	else error("required_pull_request_reviews.\($name): expected a whole number from 0 to 6")
	end;

def names: {
	users: [.users[]?.login],
	teams: [.teams[]?.slug],
	apps: [.apps[]?.slug]
};

if ($team | test("\\A[a-z0-9][a-z0-9_-]*\\z") | not) then
	error("the team is given by its slug: lower-case letters, digits, - and _")
else . end
| known("protection"; [
	"url", "required_status_checks", "enforce_admins",
	"required_pull_request_reviews", "restrictions",
	"required_linear_history", "allow_force_pushes", "allow_deletions",
	"block_creations", "required_conversation_resolution", "lock_branch",
	"allow_fork_syncing", "required_signatures"])
| if has("required_signatures") and
     ((.required_signatures | type) != "object" or .required_signatures.enabled != false) then
	error("signed commits are required here, or that setting cannot be read; the request has no field for it, so it may be switched off")
  else . end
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
		dismiss_stale_reviews: ($r | flag("dismiss_stale_reviews")),
		require_code_owner_reviews: true,
		required_approving_review_count: ($r | count("required_approving_review_count")),
		require_last_push_approval: ($r | flag("require_last_push_approval")),
		dismissal_restrictions:
			(if $r.dismissal_restrictions then $r.dismissal_restrictions | names else {} end)
	} + (if $r.bypass_pull_request_allowances
	     then ($r.bypass_pull_request_allowances | names) as $bypass
	          | if ($bypass.apps | length) > 0
	            then error("required_pull_request_reviews.bypass_pull_request_allowances: an App may bypass pull requests here (\($bypass.apps | tojson)), so review by a code owner would not bind it; take it off that list on the host first")
	            else {bypass_pull_request_allowances: $bypass} end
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
