#!/usr/bin/env bash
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
# Test for main-protection.jq. The inputs have the shape of the host's
# documented reply; none of them was produced by the real host.
#
# Needs: jq.

set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
filter=$here/../main-protection.jq
command -v jq >/dev/null 2>&1 || { echo "SKIP: jq is not installed"; exit 77; }

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
pass=0
fail=0
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $1"; }

run() { jq --arg team "${2-maintainers}" -f "$filter" "$1"; }

# is NAME FILE JQ-EXPRESSION: the expression must be true of the output.
is() {
	if [ "$(jq "$3" "$2")" = true ]; then ok; else bad "$1"; fi
}

# refused NAME FILE [TEAM]: the filter must fail and print no body.
refused() {
	local out
	if out=$(run "$2" "${3-maintainers}" 2>/dev/null); then
		bad "$1: accepted"
	elif [ -n "$out" ]; then
		bad "$1: printed a body"
	else
		ok
	fi
}

# What the plans say main has: one approval, stale approvals dismissed,
# the last push approved by someone else, nothing else.
cat >"$T/plain.json" <<'EOF'
{
  "url": "https://api.github.com/repos/o/r/branches/main/protection",
  "required_pull_request_reviews": {
    "url": "https://api.github.com/repos/o/r/branches/main/protection/required_pull_request_reviews",
    "dismiss_stale_reviews": true,
    "require_code_owner_reviews": false,
    "require_last_push_approval": true,
    "required_approving_review_count": 1
  },
  "required_signatures": {"url": "https://api.github.com/x", "enabled": false},
  "enforce_admins": {"url": "https://api.github.com/x", "enabled": false},
  "required_linear_history": {"enabled": false},
  "allow_force_pushes": {"enabled": false},
  "allow_deletions": {"enabled": false},
  "block_creations": {"enabled": false},
  "required_conversation_resolution": {"enabled": true},
  "lock_branch": {"enabled": false},
  "allow_fork_syncing": {"enabled": false}
}
EOF
run "$T/plain.json" >"$T/plain.out"
is "code owners are required" "$T/plain.out" '.required_pull_request_reviews.require_code_owner_reviews == true'
is "only the team may push" "$T/plain.out" '.restrictions == {users: [], teams: ["maintainers"], apps: []}'
is "stale approvals stay dismissed" "$T/plain.out" '.required_pull_request_reviews.dismiss_stale_reviews == true'
is "the last push still needs another's approval" "$T/plain.out" '.required_pull_request_reviews.require_last_push_approval == true'
is "the approval count is kept" "$T/plain.out" '.required_pull_request_reviews.required_approving_review_count == 1'
is "no dismissal restriction is invented" "$T/plain.out" '.required_pull_request_reviews.dismissal_restrictions == {}'
is "no bypass list is invented" "$T/plain.out" '.required_pull_request_reviews | has("bypass_pull_request_allowances") | not'
is "administrators stay unbound" "$T/plain.out" '.enforce_admins == false'
is "force pushes stay blocked" "$T/plain.out" '.allow_force_pushes == false'
is "deletion stays blocked" "$T/plain.out" '.allow_deletions == false'
is "conversation resolution is kept" "$T/plain.out" '.required_conversation_resolution == true'
is "status checks stay off" "$T/plain.out" '.required_status_checks == null'
is "every required field of the request is there" "$T/plain.out" \
	'[has("required_status_checks", "enforce_admins", "required_pull_request_reviews", "restrictions")] | all'
is "no address of the host is sent back" "$T/plain.out" '[.. | strings | select(startswith("https://"))] | length == 0'

# Settings that are on are carried as on, and lists of people as names.
jq '.enforce_admins.enabled = true
    | .required_linear_history.enabled = true
    | .lock_branch.enabled = true
    | .required_pull_request_reviews.required_approving_review_count = 2
    | .required_pull_request_reviews.dismissal_restrictions =
        {url: "https://api.github.com/x", users: [{login: "ann", id: 1}], teams: [{slug: "core", id: 2}], apps: []}
    | .required_pull_request_reviews.bypass_pull_request_allowances =
        {users: [{login: "ann", id: 1}], teams: [{slug: "core", id: 2}], apps: []}
    | .restrictions =
        {url: "https://api.github.com/x", users: [{login: "bob"}], teams: [], apps: [{slug: "pukarabsd-agent"}]}' \
	"$T/plain.json" >"$T/full.json"
run "$T/full.json" >"$T/full.out"
is "administrators stay bound" "$T/full.out" '.enforce_admins == true'
is "linear history is kept" "$T/full.out" '.required_linear_history == true'
is "a locked branch stays locked" "$T/full.out" '.lock_branch == true'
is "a count of two is kept" "$T/full.out" '.required_pull_request_reviews.required_approving_review_count == 2'
is "dismissal restrictions are carried by name" "$T/full.out" \
	'.required_pull_request_reviews.dismissal_restrictions == {users: ["ann"], teams: ["core"], apps: []}'
is "the bypass list is carried by name" "$T/full.out" \
	'.required_pull_request_reviews.bypass_pull_request_allowances == {users: ["ann"], teams: ["core"], apps: []}'
is "earlier push access is replaced, the App's included" "$T/full.out" \
	'.restrictions == {users: [], teams: ["maintainers"], apps: []}'

run "$T/plain.json" other-team >"$T/other.out"
is "the team is the one named" "$T/other.out" '.restrictions.teams == ["other-team"]'

# What the filter cannot carry is refused, not dropped.
jq '.required_status_checks = {strict: true, contexts: ["ci"], checks: [{context: "ci", app_id: null}]}' \
	"$T/plain.json" >"$T/checks.json"
refused "required status checks" "$T/checks.json"
jq '.some_new_setting = {enabled: true}' "$T/plain.json" >"$T/new.json"
refused "an unknown setting" "$T/new.json"
jq '.required_pull_request_reviews.some_new_rule = true' "$T/plain.json" >"$T/newrule.json"
refused "an unknown review rule" "$T/newrule.json"
jq 'del(.required_pull_request_reviews)' "$T/plain.json" >"$T/nopr.json"
refused "a branch without required pull requests" "$T/nopr.json"
refused "a team given as @org/name" "$T/plain.json" '@Mosaic-Software-SpA/maintainers'
refused "an empty team" "$T/plain.json" ''
echo '{"message": "Branch not protected", "status": "404"}' >"$T/404.json"
refused "the host's error reply" "$T/404.json"
refused "a team with a line break after it" "$T/plain.json" $'maintainers\n'

# An App that may bypass pull requests needs no review, so with it on the
# list the code-owner setting would not hold alone (decision BQ). It is
# refused, not dropped: people and teams on the list are carried, an App
# never is, whatever its name and whoever stands beside it.
bypass() { # bypass FILE LIST: plain.json with LIST as its bypass list
	jq --argjson list "$2" '.required_pull_request_reviews.bypass_pull_request_allowances = $list' \
		"$T/plain.json" >"$1"
}
bypass "$T/bypass.json" '{"users": [], "teams": [], "apps": [{"slug": "pukarabsd-agent", "id": 3}]}'
refused "the agent App on the bypass list" "$T/bypass.json"
bypass "$T/bypass.json" '{"users": [], "teams": [], "apps": [{"slug": "some-app", "id": 4}]}'
refused "any other App on the bypass list" "$T/bypass.json"
bypass "$T/bypass.json" '{"users": [{"login": "ann"}], "teams": [{"slug": "core"}], "apps": [{"slug": "some-app"}]}'
refused "an App on the bypass list beside people" "$T/bypass.json"
bypass "$T/bypass.json" '{"users": [], "teams": [], "apps": [{"id": 3}]}'
refused "an App on the bypass list that has no name" "$T/bypass.json"
bypass "$T/bypass.json" '{"users": [], "teams": [], "apps": [{"slug": "a\u001b[2Jb"}]}'
refused "an App whose name holds an escape sequence" "$T/bypass.json"
said=$(run "$T/bypass.json" 2>&1) || true
case $said in *$'\x1b'*) bad "the refusal shows the escape sequence as it came" ;; *) ok ;; esac
case $said in *'take it off that list'*) ok ;; *) bad "the refusal does not say what to do" ;; esac
bypass "$T/bypass.json" '{"users": [], "teams": [], "apps": []}'
run "$T/bypass.json" >"$T/bypass.out"
is "an empty bypass list is carried as empty" "$T/bypass.out" \
	'.required_pull_request_reviews.bypass_pull_request_allowances == {users: [], teams: [], apps: []}'

# Signed commits: the request has no field for the setting, so a branch
# that requires them is refused; one that does not, or a reply that does
# not mention them, is carried.
jq '.required_signatures.enabled = true' "$T/plain.json" >"$T/signed.json"
refused "required signed commits" "$T/signed.json"
jq '.required_signatures = {url: "u"}' "$T/plain.json" >"$T/signed-odd.json"
refused "a signed-commits setting that cannot be read" "$T/signed-odd.json"
jq 'del(.required_signatures)' "$T/plain.json" >"$T/unsigned.json"
run "$T/unsigned.json" >"$T/unsigned.out"
is "a reply that does not mention signed commits is carried" "$T/unsigned.out" '.restrictions.teams == ["maintainers"]'

# A setting that is absent, or not of the expected kind, is never read as
# "off": for most of them off is the weaker value.
for name in enforce_admins required_linear_history allow_force_pushes allow_deletions \
	block_creations required_conversation_resolution lock_branch allow_fork_syncing; do
	jq --arg n "$name" 'del(.[$n])' "$T/plain.json" >"$T/odd.json"
	refused "$name absent" "$T/odd.json"
	jq --arg n "$name" '.[$n] = {url: "u"}' "$T/plain.json" >"$T/odd.json"
	refused "$name without a value" "$T/odd.json"
	jq --arg n "$name" '.[$n] = {enabled: null}' "$T/plain.json" >"$T/odd.json"
	refused "$name set to null" "$T/odd.json"
	jq --arg n "$name" '.[$n] = {Enabled: true}' "$T/plain.json" >"$T/odd.json"
	refused "$name spelt differently" "$T/odd.json"
	jq --arg n "$name" '.[$n] = {enabled: "yes"}' "$T/plain.json" >"$T/odd.json"
	refused "$name as a word" "$T/odd.json"
done
for name in dismiss_stale_reviews require_last_push_approval; do
	jq --arg n "$name" 'del(.required_pull_request_reviews[$n])' "$T/plain.json" >"$T/odd.json"
	refused "$name absent" "$T/odd.json"
	jq --arg n "$name" '.required_pull_request_reviews[$n] = "true"' "$T/plain.json" >"$T/odd.json"
	refused "$name as a word" "$T/odd.json"
done
jq 'del(.required_pull_request_reviews.required_approving_review_count)' "$T/plain.json" >"$T/odd.json"
refused "the approval count absent" "$T/odd.json"
for value in '"6"' 1.5 -1 7 null; do
	jq --argjson v "$value" '.required_pull_request_reviews.required_approving_review_count = $v' \
		"$T/plain.json" >"$T/odd.json"
	refused "an approval count of $value" "$T/odd.json"
done
echo '{"required_pull_request_reviews": {}}' >"$T/bare.json"
refused "a reply with nothing but an empty review block" "$T/bare.json"
jq '.required_pull_request_reviews.required_approving_review_count = 0' "$T/plain.json" >"$T/zero.json"
run "$T/zero.json" >"$T/zero.out"
is "an approval count of nought is kept, not raised or dropped" "$T/zero.out" \
	'.required_pull_request_reviews.required_approving_review_count == 0'

echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
