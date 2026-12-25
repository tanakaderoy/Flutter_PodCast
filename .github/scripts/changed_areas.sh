#!/usr/bin/env bash
# Reads changed file paths on stdin and prints which CI jobs they need, as
# GitHub output lines. Anything not listed here needs every Dart job and an APK.
set -euo pipefail

checks=false build=false rules=false

while IFS= read -r path; do
  case "$path" in
    '') ;;
    # Docs and repo metadata: nothing to run.
    *.md | docs/* | LICENSE | .gitignore | \
      .github/ISSUE_TEMPLATE/* | .github/dependabot.yml | .github/labeler.yml) ;;
    # Root screenshots. App assets live under assets/, android/ and ios/.
    *.png)
      if [[ "$path" == */* ]]; then checks=true build=true; fi ;;
    firestore.rules | firebase.json | firebase/*) rules=true ;;
    # Tests cannot change the APK.
    test/* | packages/*/test/* | analysis_options.yaml) checks=true ;;
    # Workflows and CI scripts change no app code. To try a CI change on every
    # job, run the CI workflow by hand on the branch.
    .github/workflows/* | .github/scripts/*) ;;
    *) checks=true build=true ;;
  esac
done

printf 'checks=%s\nbuild=%s\nrules=%s\n' "$checks" "$build" "$rules"
