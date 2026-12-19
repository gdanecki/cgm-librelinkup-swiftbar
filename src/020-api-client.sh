# --- API client version ----------------------------------------------------------------------
# The API rejects too old app versions. The default version can be changed in the config
# (LLU_CLIENT_VERSION), and when the server demands a newer one (data.minimumVersion) the plugin adopts it
# on its own and remembers it in cache/client_version.
ver_re='^[0-9]{1,4}(\.[0-9]{1,4}){1,3}$'
ver_gt() {  # ver_gt A B: succeeds when version A is newer than B
  local IFS=. i x y
  # shellcheck disable=SC2206  # splitting the version strings on "." is the point
  local -a a=($1) b=($2)
  for i in 0 1 2 3; do
    x=$(( 10#${a[i]:-0} )); y=$(( 10#${b[i]:-0} ))
    (( x > y )) && return 0
    (( x < y )) && return 1
  done
  return 1
}
# init_client_version: the version sent to the API: the default, the configured one, or a newer one learned earlier.
init_client_version() {
  local cv
  CLIENT_VERSION=4.16.0
  if [ -n "${LLU_CLIENT_VERSION:-}" ]; then
    if [[ $LLU_CLIENT_VERSION =~ $ver_re ]]; then CLIENT_VERSION=$LLU_CLIENT_VERSION
    else cfg_warn invalid LLU_CLIENT_VERSION "$LLU_CLIENT_VERSION" "$CLIENT_VERSION"; fi
  fi
  VERSION_CACHE="$CACHE_DIR/client_version"
  if [ -r "$VERSION_CACHE" ]; then
    read -r cv < "$VERSION_CACHE"
    [[ $cv =~ $ver_re ]] && ver_gt "$cv" "$CLIENT_VERSION" && CLIENT_VERSION=$cv
  fi
}
init_client_version
set_headers() {
  # --connect-timeout: a hung network (e.g. a captive portal) does not block the menu for the full 15 s.
  H=(-s --connect-timeout 5 -m 15 -H "Content-Type: application/json" -H "product: llu.android" -H "version: $CLIENT_VERSION")
}
set_headers

# learn_version: if the server reply contains a data.minimumVersion newer than ours, adopts it,
# remembers it and returns 0 (the caller should repeat the request). Otherwise returns 1.
learn_version() {
  local v
  [[ $HTTP_BODY == *minimumVersion* ]] || return 1
  v=$(jq -r '.data.minimumVersion // empty' <<<"$HTTP_BODY" 2>/dev/null)
  [[ $v =~ $ver_re ]] && ver_gt "$v" "$CLIENT_VERSION" || return 1
  CLIENT_VERSION=$v; set_headers
  ensure_dir "${VERSION_CACHE%/*}"; echo "$v" > "$VERSION_CACHE" 2>/dev/null
  return 0
}

