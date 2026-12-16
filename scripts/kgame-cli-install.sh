#!/bin/bash
# Invoked only after the user chooses a provider. Install its native CLI in
# kgame's own directory without invoking the CLI or a remote shell script.
set -euo pipefail
umask 077
fail() { printf 'kgame CLI: %s\n' "$1" >&2; exit 1; }
[[ $# == 1 ]] || fail 'expected claude, codex or grok'
provider="$1"
case "$provider" in
  codex)
    # Install both signed binaries together using the updater's atomic staging.
    exec /bin/bash "$(/usr/bin/dirname "$0")/kgame-update.sh" codex --install
    ;;
  claude)
    # https://downloads.claude.ai/claude-code-releases/2.1.348/manifest.json
    version=2.1.348
    url="https://downloads.claude.ai/claude-code-releases/$version/darwin-arm64/claude"
    sha=a95db1e78c6bc8c8554f5b88f3db8876b0990f60947bfc394bfd6aab237dedfc
    bytes=327151168
    team=Q6L2SF6YDW
    identifier=com.anthropic.claude-code
    ;;
  grok)
    # https://x.ai/cli/unified/agent-host-2.0.21-macos-aarch64.sha256
    version=2.0.21
    identifier="agent-host-$version-macos-aarch64"
    url="https://x.ai/cli/unified/$identifier"
    sha=c4f9068969649f2b16253efd237348d93f34dd06d4f423422e756f149a8662e9
    bytes=319811680
    team=5Y6N3AJ54S
    ;;
  *) fail 'expected claude, codex or grok' ;;
esac

[[ "$EUID" != 0 ]] || fail 'run as the current user without sudo'
[[ "$(/usr/bin/uname -s)" == Darwin && "$(/usr/sbin/sysctl -n hw.optional.arm64)" == 1 ]] ||
  fail 'requires an Apple Silicon Mac'
[[ "${HOME:-}" == /* && "$HOME" != / && -d "$HOME" ]] || fail 'missing home directory'
base="$HOME/.kwrok"
bin="$base/bin"
dest="$bin/$provider"
[[ ! -L "$base" && ! -L "$bin" ]] || fail 'install directory cannot be a symbolic link'
/bin/mkdir -p "$bin"
[[ -O "$base" && -O "$bin" && -d "$bin" ]] || fail 'install directory is not owned by the current user'

verify() {
  local f="$1" digest requirement
  [[ -f "$f" && ! -L "$f" && -O "$f" && "$(/usr/bin/stat -f %z "$f")" == "$bytes" ]] || return 1
  digest="$(/usr/bin/shasum -a 256 < "$f")" || return 1
  [[ "${digest%% *}" == "$sha" ]] || return 1
  requirement="anchor apple generic and identifier \"$identifier\" and certificate leaf[subject.OU] = \"$team\" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists"
  /usr/bin/codesign --verify --strict -R="$requirement" "$f"
}

if [[ -e "$dest" || -L "$dest" ]]; then
  [[ -x "$dest" ]] && verify "$dest" || fail "existing $provider differs from the verified version and was left intact"
else
  # Publish an already verified file atomically on the same volume. A second
  # concurrent request may win the link. Never replace another installation.
  tmp=''
  cleanup() {
    trap '' HUP INT TERM
    if [[ -n "$tmp" && -d "$tmp" && ! -L "$tmp" ]]; then
      # FD 5 identifies exactly the file this invocation created. The app
      # may already have removed it after a cancellation or on shutdown.
      if [[ -f "$tmp/payload" && ! -L "$tmp/payload" ]] &&
         owned="$(/usr/bin/stat -f '%d:%i' <&5)" && current="$(/usr/bin/stat -f '%d:%i' "$tmp/payload")" &&
         [[ "$owned" == "$current" ]]; then
        /bin/rm "$tmp/payload" || true
      fi
      /bin/rmdir "$tmp" 2>/dev/null || true
    fi
  }
  trap cleanup EXIT
  trap 'exit 1' HUP INT TERM
  if [[ -n "${KGAME_INSTALL_STAGE:-}" ]]; then
    stage="$KGAME_INSTALL_STAGE"
    [[ "$stage" == "$bin/.install-$provider."???????????? && "${stage##*/}" =~ ^\.install-(claude|grok)\.[a-zA-Z0-9]{12}$ &&
       -d "$stage" && -O "$stage" && ! -L "$stage" && ! -e "$stage/payload" && ! -L "$stage/payload" ]] ||
      fail 'invalid temporary install directory'
    tmp="$stage"
  else
    tmp="$(/usr/bin/mktemp -d "$bin/.install-$provider.XXXXXXXXXXXX")"
  fi
  set -C
  exec 5>"$tmp/payload"
  set +C
  /usr/bin/curl -q --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
    --connect-timeout 15 --max-time 300 --max-filesize "$bytes" -o - "$url" >&5 ||
    fail "failed to download $provider $version"
  verify "$tmp/payload" || fail "$provider $version failed size, SHA-256 or Apple Developer ID verification"
  /bin/chmod 700 "$tmp/payload"
  if ! /bin/ln -h "$tmp/payload" "$dest" 2>/dev/null; then
    [[ -x "$dest" ]] && verify "$dest" || fail "could not install $provider without replacing an existing file"
  fi
fi
printf '%s %s\n' "$provider" "$version"
