# Shared by actions/stash-put and actions/stash-get (garage49 RULES.md, "Artifacts").
# The farm's internal object store (S3 API) is named only by the runner environment: INTERNAL_STASH_URL,
# INTERNAL_STASH_BUCKET, INTERNAL_STASH_KEY_ID, INTERNAL_STASH_SECRET (runner .env; a container job finds the same lines in
# $RUNNER_TEMP/.stash.env, written by the runner's job-started hook). Nothing internal is written in this repository.
stash_load() {
  if [ -z "${INTERNAL_STASH_URL:-}" ] && [ -n "${RUNNER_TEMP:-}" ] && [ -f "$RUNNER_TEMP/.stash.env" ]; then
    set -a; . "$RUNNER_TEMP/.stash.env"; set +a
  fi
  [ -n "${INTERNAL_STASH_URL:-}" ] && [ -n "${INTERNAL_STASH_BUCKET:-}" ] && [ -n "${INTERNAL_STASH_KEY_ID:-}" ] && [ -n "${INTERNAL_STASH_SECRET:-}" ]
}
# one object per stash: <owner>/<repo>/<run id>/<name>.tgz; the bucket's lifecycle rule deletes it after a day
stash_prefix() { printf '%s/%s/' "$GITHUB_REPOSITORY" "$GITHUB_RUN_ID"; }
# x-amz-content-sha256 is set explicitly: curl before 8.x leaves it out and S3 servers answer 400 (the transport is HTTPS)
stash_curl() { curl -sS --retry 3 --retry-all-errors --aws-sigv4 "aws:amz:garage:s3" --user "$INTERNAL_STASH_KEY_ID:$INTERNAL_STASH_SECRET" -H "x-amz-content-sha256: UNSIGNED-PAYLOAD" "$@"; }
stash_url() { printf '%s/%s/%s' "${INTERNAL_STASH_URL%/}" "$INTERNAL_STASH_BUCKET" "$1"; }
