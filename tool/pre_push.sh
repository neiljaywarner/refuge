#!/bin/sh
# Local pre-push checks, limited to changes committed against origin/develop.
set -u
cd "$(git rev-parse --show-toplevel)" || exit 0

step=$1
base=origin/develop
tmp=$(mktemp -d) || { echo "warning: cannot create temporary files; skipping $step."; exit 0; }
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

has() { command -v "$1" >/dev/null 2>&1; }

# Secret scanning uses the actual outgoing refs and has its own history fallback.
: > "$tmp/all"
if [ "$step" != gitleaks ]; then
  if ! git -c core.quotePath=false diff --no-renames --name-only "$base...HEAD" -- > "$tmp/all" 2>/dev/null; then
    echo "warning: cannot compare HEAD with $base; skipping $step. Run git fetch origin develop."
    exit 0
  fi
fi
: > "$tmp/dart"
: > "$tmp/all-dart"
while IFS= read -r f; do
  case "$f" in
    *.dart)
      printf '%s\n' "$f" >> "$tmp/all-dart"
      if [ -f "$f" ]; then printf '%s\n' "$f" >> "$tmp/dart"; fi
      ;;
  esac
done < "$tmp/all"

package_of() {
  d=$(dirname -- "$1")
  while [ "$d" != "." ] && [ "$d" != "/" ]; do
    if [ -f "$d/pubspec.yaml" ]; then printf '%s\n' "$d"; return; fi
    d=$(dirname -- "$d")
  done
  echo .
}

relative_to() {
  if [ "$1" = . ]; then printf '%s\n' "$2"
  else printf '%s\n' "$2" | sed "s|^$1/||"
  fi
}

no_dart() {
  if [ ! -s "$tmp/dart" ]; then
    echo "No changed Dart files; skipping $step."
    exit 0
  fi
}

deps() {
  if [ -f "$1/.dart_tool/package_config.json" ]; then return 0; fi
  echo "warning: dependencies are missing in $1; skipping $step for this package."
  return 1
}

case "$step" in
  format)
    has dart || { echo "dart is not installed; skipping dart format."; exit 0; }
    no_dart
    set --
    while IFS= read -r f; do set -- "$@" "./$f"; done < "$tmp/dart"
    dart format --output=none --set-exit-if-changed -l 100 "$@"
    ;;

  analyze)
    if has dart; then analyzer=dart
    elif has flutter; then analyzer=flutter
    else echo "dart and flutter are not installed; skipping analysis."; exit 0
    fi
    no_dart
    while IFS= read -r f; do package_of "$f"; done < "$tmp/dart" | sort -u > "$tmp/packages"
    while IFS= read -r p; do
      deps "$p" || continue
      set --
      while IFS= read -r f; do
        if [ "$(package_of "$f")" = "$p" ]; then
          set -- "$@" "./$(relative_to "$p" "$f")"
        fi
      done < "$tmp/dart"
      if [ "$analyzer" = dart ]; then
        (cd "$p" && dart analyze "$@") || warn_analyze=1
      else
        (cd "$p" && flutter analyze --no-pub --no-fatal-infos "$@") || warn_analyze=1
      fi
    done < "$tmp/packages"
    if [ "${warn_analyze:-0}" = 1 ]; then
      echo "warning: analysis reported issues in changed files; this check does not block the push."
    fi
    exit 0
    ;;

  tests)
    if [ ! -s "$tmp/all-dart" ]; then
      echo "No changed Dart files; skipping tests."
      exit 0
    fi
    : > "$tmp/tests"
    while IFS= read -r f; do
      p=$(package_of "$f")
      r=$(relative_to "$p" "$f")
      name=$(basename -- "$r" .dart)
      target=
      case "$r" in
        test/*_test.dart)
          if [ -f "$p/$r" ]; then target=$r; fi
          ;;
        test/*|integration_test/*)
          echo "Skipping tests for $f."
          continue
          ;;
        *)
          case "$r" in
            lib/src/features/*/*|lib/src/core/*/*)
              area=$(printf '%s\n' "$r" | cut -d/ -f3)
              feature=$(printf '%s\n' "$r" | cut -d/ -f4)
              candidate=test/$area/$feature
              if [ -d "$p/$candidate" ] && [ -n "$(find "$p/$candidate" -type f -name '*_test.dart' -print | head -n 1)" ]; then
                target=$candidate
              fi
              ;;
          esac
          if [ -z "$target" ] && [ -d "$p/test" ]; then
            match=$(find "$p/test" -type f -name "$name"_test.dart -print)
            if [ -n "$match" ] && [ "$(printf '%s\n' "$match" | wc -l | tr -d ' ')" = 1 ]; then
              target=$(relative_to "$p" "$match")
            fi
          fi
          ;;
      esac
      if [ -n "$target" ]; then
        printf '%s\t%s\n' "$p" "$target" >> "$tmp/tests"
      else
        echo "No clear test mapping for $f; skipping tests for this file."
      fi
    done < "$tmp/all-dart"

    if [ ! -s "$tmp/tests" ]; then
      echo "No related tests found; skipping tests."
      exit 0
    fi
    sort -u "$tmp/tests" > "$tmp/sorted-tests"
    cut -f1 "$tmp/sorted-tests" | sort -u > "$tmp/packages"
    while IFS= read -r p; do
      deps "$p" || continue
      set --
      while IFS="$(printf '\t')" read -r tp target; do
        [ "$tp" = "$p" ] || continue
        covered=0
        d=$(dirname -- "$target")
        while [ "$d" != "." ] && [ "$d" != "/" ]; do
          if grep -Fqx "$(printf '%s\t%s' "$p" "$d")" "$tmp/sorted-tests"; then covered=1; fi
          d=$(dirname -- "$d")
        done
        [ "$covered" = 1 ] || set -- "$@" "./$target"
      done < "$tmp/sorted-tests"

      runner=dart
      if [ ! -f "$p/pubspec.yaml" ]; then continue; fi
      if grep -Eq 'sdk:[[:space:]]*flutter' "$p/pubspec.yaml"; then runner=flutter; fi
      if ! has "$runner"; then
        echo "$runner is not installed; skipping tests in $p."
        continue
      fi
      echo "Running related tests in $p: $*"
      result=0
      if [ "$runner" = flutter ]; then
        (cd "$p" && flutter test --no-pub --reporter compact "$@") > "$tmp/test-output" 2>&1 || result=$?
      else
        (cd "$p" && dart test -r expanded "$@") > "$tmp/test-output" 2>&1 || result=$?
      fi
      if [ "$result" = 0 ]; then
        echo "Related tests passed in $p."
      else
        tail -n 60 "$tmp/test-output"
        echo "warning: related tests failed in $p; this check does not block the push."
      fi
    done < "$tmp/packages"
    exit 0
    ;;

  gitleaks)
    has gitleaks || { echo "gitleaks is not installed; skipping secret scan."; exit 0; }
    : > "$tmp/refs"
    saw_input=0
    if [ "${2:-}" = stdin ] && [ ! -t 0 ]; then
      while read -r local_ref local_oid remote_ref remote_oid; do
        [ -n "$local_oid" ] || continue
        saw_input=1
        case "$local_oid" in
          *[!0]*) printf '%s\n' "$local_oid" >> "$tmp/refs" ;;
        esac
      done
    fi
    if [ "$saw_input" = 0 ]; then
      git rev-parse HEAD > "$tmp/refs" || exit 1
    fi
    if [ ! -s "$tmp/refs" ]; then
      echo "No outgoing commits; skipping gitleaks."
      exit 0
    fi

    scanner=detect
    if gitleaks git --help 2>&1 </dev/null | grep -q -- '--log-opts'; then
      scanner=git
    fi
    scan_failed=0
    sort -u "$tmp/refs" > "$tmp/sorted-refs"
    while read -r target; do
      commit=$(git rev-parse --verify --quiet "$target^{commit}") || {
        echo "error: cannot resolve outgoing ref $target to a commit for gitleaks." >&2
        scan_failed=1
        continue
      }
      if merge_base=$(git merge-base "$base" "$commit" 2>/dev/null); then
        if [ "$merge_base" = "$commit" ]; then
          echo "No commits beyond $base in $commit; skipping gitleaks."
          continue
        fi
        range="$merge_base..$commit"
      else
        # Scan all history when the outgoing commit has no common base.
        range=$commit
      fi
      echo "Scanning outgoing commits: $range"
      gitleaks "$scanner" --redact --no-banner --log-opts="$range" . </dev/null || scan_failed=1
    done < "$tmp/sorted-refs"
    exit "$scan_failed"
    ;;

  file-count)
    count=$(wc -l < "$tmp/all" | tr -d ' ')
    if [ "$count" -gt 15 ]; then
      echo "warning: $count changed files compared with $base (recommended maximum: 15)."
    else
      echo "$count changed files compared with $base (recommended maximum: 15)."
    fi
    exit 0
    ;;

  dcm)
    if ! command -v dcm >/dev/null 2>&1; then
      echo "dcm is not installed; skipping dcm analyze."
      exit 0
    fi
    if ! dcm license >/dev/null 2>&1; then
      echo "dcm is installed but not activated; skipping dcm analyze."
      exit 0
    fi
    no_dart
    while IFS= read -r f; do package_of "$f"; done < "$tmp/dart" | sort -u > "$tmp/packages"
    while IFS= read -r p; do
      deps "$p" || continue
      # Analyze only directories containing changed files, excluding nested packages.
      while IFS= read -r f; do
        if [ "$(package_of "$f")" = "$p" ]; then dirname -- "$f"; fi
      done < "$tmp/dart" | sort -u > "$tmp/dirs"
      while IFS= read -r d; do
        if [ "$d" = . ]; then
          echo "warning: skipping directory-wide DCM analysis of the repository root."
          continue
        fi
        if ! dcm analyze --root-folder=. "./$d"; then
          echo "warning: DCM reported issues in $d; directory analysis may include existing issues and does not block the push."
        fi
      done < "$tmp/dirs"
    done < "$tmp/packages"
    exit 0
    ;;
  *)
    echo "Unknown pre-push check: $step" >&2
    exit 2
    ;;
esac
