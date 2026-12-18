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

# --- clicking an error line shows what the server said --------------------------------------------------------------
test_error_line_links_to_the_servers_reply() {
  local out; out=$(plug FK_MODE=503)
  assert_contains "$out" "LibreLinkUp server error (HTTP 503) | color=red shell=$SB/plugin.sh param1=--show-error terminal=false" "a server error line can be clicked"
  assert_file "$C/lasterror" "the failed exchange was recorded"
  assert_eq "$(stat -f %Lp "$C/lasterror")" "600" "privately"
  plug -- --show-error >/dev/null
  local d; d=$(cat "$SB/errdialog.log")
  assert_contains "$d" "Request: api-eu.libreview.io/llu/connections" "the dialog names the request"
  assert_contains "$d" "HTTP status: 503" "the status"
  assert_contains "$d" "Server response: {}" "and the server's reply"
  assert_contains "$d" "title: LibreLinkUp server response" "with a title"
  assert_contains "$d" "copy: Copy" "and a Copy button"
  assert_not_contains "$(cat "$SB/curl.log")" "show-error" "(showing it makes no request)"
}

test_network_error_line_explains_curls_status() {
  local out; out=$(plug FK_MODE=network)
  assert_contains "$out" "param1=--show-error" "an unreachable server: clickable too"
  plug -- --show-error >/dev/null
  assert_contains "$(cat "$SB/errdialog.log")" "No response from the server (could not resolve the host name)" "curl's exit status in words"
  out=$(plug FK_MODE=network LANG_CODE=pl); plug LANG_CODE=pl -- --show-error >/dev/null
  assert_contains "$(cat "$SB/errdialog.log")" "Brak odpowiedzi serwera" "Polish"
}

test_error_reply_is_cleaned_before_it_is_stored() {
  plug FK_MODE=503 FK_BODY='{"data":{"authTicket":{"token":"SECRET.abc-1"}},"x":1}' >/dev/null
  assert_not_contains "$(cat "$C/lasterror")" "SECRET" "a token in the reply is masked"
  assert_contains "$(cat "$C/lasterror")" '"token":"***"' "and the rest of the reply is kept"
  plug FK_MODE=503 FK_BODY="$(printf 'x%.0s' $(seq 1 4000))" >/dev/null
  assert_eq "$(sed -n 5p "$C/lasterror" | wc -c | tr -d ' ')" "1501" "a long reply is cut at 1500 characters"
  plug FK_MODE=503 FK_BODY="$(printf 'a\001b\033[31mc')" >/dev/null
  assert_not_contains "$(sed -n 5p "$C/lasterror" | LC_ALL=C tr -d ' [:print:]')" "a" "control characters are replaced"
  assert_not_contains "$(cat "$C/lasterror")" "password" "the request, with the password, is never stored"
}

test_error_record_is_dropped_when_the_server_answers_again() {
  plug FK_MODE=503 >/dev/null
  assert_file "$C/lasterror" "recorded"
  local out; out=$(plug)
  assert_no_file "$C/lasterror" "a good reply removes it"
  assert_not_contains "$out" "show-error" "and no error line is left to click"
}

test_login_pause_keeps_the_signin_reply_and_local_errors_have_no_link() {
  local t out; t=$(date +%s); rm -f "$C/token"
  out=$(plug FK_MODE=rejected NOW_FIX=$t)
  assert_contains "$out" "Sign-in rejected by the server (HTTP 401)" "the sign-in was rejected"
  assert_contains "$out" "param1=--show-error" "its reply can be shown"
  local before; before=$(cat "$C/lasterror")
  out=$(plug FK_MODE=rejected NOW_FIX=$((t + 60)))
  assert_contains "$out" "next attempt in" "during the pause no new request is made"
  assert_eq "$(cat "$C/lasterror")" "$before" "so the recorded reply is still the sign-in's"
  assert_contains "$out" "param1=--show-error" "and is still clickable"
  rm -f "$C"/lasterror "$C/token" "$C/loginfail"
  out=$(plug FK_NO_PASSWORD=1)
  assert_contains "$out" "Password not found in the macOS Keychain" "a local problem (no password)"
  assert_not_contains "$out" "show-error" "has nothing from the server to show"
}

test_show_error_without_a_record() {
  plug -- --show-error >/dev/null
  assert_contains "$(cat "$SB/errdialog.log")" "No failed request is recorded" "a plain message"
}

test_an_old_format_token_gets_its_account_hash_once() {
  local want; want=$(printf %s u | /usr/bin/shasum -a 256 | cut -d' ' -f1)
  echo "tok.en-1 u" > "$C/token"
  plug >/dev/null
  assert_eq "$(awk '{print NF}' "$C/token")" "3" "the token file now has three fields"
  assert_eq "$(awk '{print $3}' "$C/token")" "$want" "the third is the account hash"
  assert_eq "$(awk '{print $1, $2}' "$C/token")" "tok.en-1 u" "the token and the user id are untouched"
  assert_eq "$(stat -f %Lp "$C/token")" "600" "and it is still private"
  assert_eq "$(grep -c . "$SB/shasum.log")" "1" "the hash was computed this once"
  plug >/dev/null; plug >/dev/null
  assert_eq "$(grep -c . "$SB/shasum.log")" "1" "and never again on the next refreshes"
  assert_contains "$(cat "$SB/curl.log")" "k=1 authargv=0" "the requests still carry the token (and not in the arguments)"
}

test_a_damaged_token_is_not_rewritten() {
  echo 'tok;en u' > "$C/token"
  local out; out=$(plug FK_MODE=good 2>&1)
  assert_not_contains "$(cat "$C/token")" "$(printf %s u | /usr/bin/shasum -a 256 | cut -c1-16)" "a token with unsafe characters is not given a hash"
  assert_contains "$(cat "$SB/curl.log")" "/llu/auth/login" "it is not used: the plugin signs in again"
  echo 'tok.en-1 u$(touch x)' > "$C/token"; plug >/dev/null 2>&1
  assert_eq "$(awk '{print $1}' "$C/token")" "NEWTOKEN.abc-1" "nor is a user id with unsafe characters: the plugin signs in again instead"
  assert_no_file "$SB/x" "and nothing in it was executed"
}

run_tests
finish
