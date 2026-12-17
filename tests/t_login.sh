#!/bin/bash
# Sign-in and session handling: token renewal, back-off, region redirects, client version, secrets in arguments.
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

logins() { local n; n=$(grep -c 'auth/login' "$SB/curl.log" 2>/dev/null || true); echo "${n:-0}"; }

test_expired_token_is_renewed() {
  local out; out=$(plug FK_MODE=expired)
  assert_eq "$(first_line "$out")" "120 →" "the reading is shown after a transparent re-login"
  assert_eq "$(logins)" "1" "exactly one sign-in"
  assert_eq "$(awk '{print $1; print NF}' "$C/token" | tr '\n' ' ')" "NEWTOKEN.abc-1 3 " "the new token is stored with the account hash"
}

test_no_token_signs_in() {
  rm -f "$C/token"
  assert_eq "$(first_line "$(plug FK_MODE=expired)")" "120 →" "sign-in without a cached token"
  assert_no_file "$C/loginfail" "no back-off after a success"
}

test_old_token_format_still_works() {
  assert_eq "$(first_line "$(plug)")" "120 →" "token file with two fields"
  assert_match "$(cat "$SB/kfile.last")" 'Account-Id: [0-9a-f]{64}' "the account hash is computed on the fly"
}

test_rejected_signin_backs_off() {
  rm -f "$C/token"
  local out t; t=$(date +%s); out=$(plug FK_MODE=rejected NOW_FIX=$t)
  assert_contains "$out" "Sign-in rejected by the server (HTTP 401)" "reason shown"
  assert_eq "$(awk '{print $2, $3}' "$C/loginfail")" "rejected 401" "kind and code are stored"
  assert_eq "$(logins)" "1" "one attempt so far"
  out=$(plug FK_MODE=rejected NOW_FIX=$((t + 60)))
  assert_eq "$(logins)" "1" "no second attempt inside the pause"
  assert_contains "$out" "(next attempt in 9 min)" "the menu says when the next attempt is"
  plug FK_MODE=rejected NOW_FIX=$((t + 11 * 60)) >/dev/null
  assert_eq "$(logins)" "2" "after the pause it tries again"
}

test_new_terms_of_use() {
  rm -f "$C/token"
  local out; out=$(plug FK_MODE=terms)
  assert_contains "$out" "Accept the new terms of use" "terms reason"
  assert_eq "$(awk '{print $2}' "$C/loginfail")" "terms" "recorded as terms"
}

test_network_failure_does_not_sign_in_again() {
  plug FK_MODE=network >/dev/null
  assert_eq "$(logins)" "0" "a dead network is no reason to sign in"
  rm -f "$C/token"; plug FK_MODE=network >/dev/null
  assert_no_file "$C/loginfail" "and a failed sign-in without network starts no back-off"
}

test_server_errors_do_not_sign_in_again() {
  plug FK_MODE=500 >/dev/null; plug FK_MODE=429 >/dev/null
  assert_eq "$(logins)" "0" "5xx and 429 keep the token"
  assert_file "$C/token" "token untouched"
}

test_password_missing_from_keychain() {
  rm -f "$C/token"
  local out; out=$(plug FK_NO_PASSWORD=1)
  assert_contains "$out" "Password not found in the macOS Keychain" "clear reason"
  assert_eq "$(logins)" "0" "no request is made without a password"
}

test_region_redirect() {
  rm -f "$C/token"
  local out; out=$(plug FK_MODE=redirect)
  assert_eq "$(first_line "$out")" "120 →" "signed in on the server of the right region"
  assert_eq "$(cat "$C/region")" "eu de" "the redirect is remembered"
  : > "$SB/curl.log"
  plug FK_MODE=redirect >/dev/null
  assert_not_contains "$(cat "$SB/curl.log")" "api-eu.libreview.io" "next runs go straight to the new region"
  : > "$SB/curl.log"
  plug FK_MODE=redirect LLU_REGION=us >/dev/null
  assert_contains "$(cat "$SB/curl.log")" "api-us.libreview.io" "a different configured region ignores the remembered one"
}

test_client_version_is_learned() {
  rm -f "$C/token"
  local out; out=$(plug FK_MODE=minver)
  assert_eq "$(first_line "$out")" "120 →" "works after the server demanded a newer version"
  assert_eq "$(cat "$C/client_version")" "4.99.0" "the version is remembered"
  assert_contains "$(cat "$SB/curl.log")" "ver=4.16.0" "the first request used the default"
  : > "$SB/curl.log"
  plug FK_MODE=minver >/dev/null
  assert_not_contains "$(cat "$SB/curl.log")" "ver=4.16.0" "later runs use the learned version"
  plug FK_MODE=minver LLU_CLIENT_VERSION=4.1.0 >/dev/null
  assert_not_contains "$(tail -1 "$SB/curl.log")" "ver=4.1.0" "a lower configured version never downgrades"
}

test_client_version_demanded_by_connections() {
  : > "$SB/curl.log"
  local out; out=$(plug FK_MODE=minver)
  assert_eq "$(first_line "$out")" "120 →" "a 920 on the connections request is retried"
  assert_eq "$(cat "$C/client_version")" "4.99.0" "…and remembered"
}

test_secrets_stay_out_of_arguments() {
  echo "SECRETTOKEN.abc-1 u" > "$C/token"
  plug >/dev/null
  assert_contains "$(cat "$SB/curl.log")" "k=1 authargv=0" "the token goes through -K, not through an argument"
  assert_contains "$(cat "$SB/kfile.last")" "Bearer SECRETTOKEN.abc-1" "…and is in the config handed to curl"
}

test_unsafe_token_is_not_used() {
  printf 'ab"cd\\nheader=x u\n' > "$C/token"
  plug >/dev/null
  assert_not_contains "$(cat "$SB/kfile.last" 2>/dev/null)" 'header=x' "a token with quotes cannot inject a header"
  assert_eq "$(logins)" "1" "it is treated as invalid and the plugin signs in again"
}

run_tests
finish
