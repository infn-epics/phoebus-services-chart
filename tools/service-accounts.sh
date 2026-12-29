#!/bin/sh
# Accounts of a beamline for the dashboard and the automatic jobs, in place of Phoebus's example accounts.
#
#   tools/service-accounts.sh <namespace> <values.yaml> [--measurements]
#   tools/service-accounts.sh <namespace> --channelfinder
#
# Makes a random password for each account and keeps it only in a Secret of the namespace (keys username,
# password). For Olog it also writes the password's bcrypt hash into the values file, in place of
# REPLACE-HASH-<account>. No password is printed or written to disk. Run it before the change is pushed:
# it replaces the Secrets if they exist, and the services take them over when they restart.
#
#   Secret                    account            used by
#   dashboard-olog            epik8s-dashboard   the dashboard's logbook page
#   dashboard-saverestore     epik8s-dashboard   the dashboard's Save & Restore page
#   olog-jobs                 logbook-jobs       the nightly backup and the ARGUS upload
#   saverestore-measurements  measurements       with --measurements: the job of SPARC
#   channelfinder-feeder      epics              with --channelfinder, which makes only this one: ChannelFinder
#                                                and its nightly feeder
#
# Needs kubectl (KUBECONFIG decides the cluster) and htpasswd.
set -eu
[ $# -ge 2 ] || { sed -n '2,23p' "$0"; exit 2; }
ns=$1 values=$2 extra=${3:-}

password() { od -An -N24 -tx1 /dev/urandom | tr -d ' \n'; }
secret() { # name account password
  printf 'apiVersion: v1\nkind: Secret\nmetadata: {name: %s, namespace: %s}\ntype: Opaque\nstringData: {username: "%s", password: "%s"}\n' "$1" "$ns" "$2" "$3" | kubectl apply -f - >/dev/null
  echo "Secret $ns/$1: account $2"
}
if [ "$values" = "--channelfinder" ]; then
  kubectl get namespace "$ns" >/dev/null
  secret channelfinder-feeder epics "$(password)"
  exit
fi

[ -f "$values" ] || { echo "$values does not exist" >&2; exit 1; }
command -v htpasswd >/dev/null || { echo "htpasswd is missing" >&2; exit 1; }
for account in epik8s-dashboard logbook-jobs; do
  grep -q "REPLACE-HASH-$account" "$values" || { echo "$values has no REPLACE-HASH-$account: were the accounts made already?" >&2; exit 1; }
done
kubectl get namespace "$ns" >/dev/null

olog() { # name account
  p=$(password)
  hash=$(printf '%s' "$p" | htpasswd -niBC 12 x | cut -d: -f2 | tr -d '\r\n')
  case $hash in '$2'*) ;; *) echo "htpasswd gave no bcrypt hash" >&2; exit 1;; esac
  secret "$1" "$2" "$p"
  HASH=$hash ACCOUNT=$2 awk '{ i = index($0, "REPLACE-HASH-" ENVIRON["ACCOUNT"]); if (i) $0 = substr($0, 1, i - 1) ENVIRON["HASH"] substr($0, i + length("REPLACE-HASH-" ENVIRON["ACCOUNT"])); print }' "$values" > "$values.new"
  cat "$values.new" > "$values"; rm "$values.new"
}
olog dashboard-olog epik8s-dashboard
olog olog-jobs logbook-jobs
secret dashboard-saverestore epik8s-dashboard "$(password)"
[ "$extra" = "--measurements" ] && secret saverestore-measurements measurements "$(password)"
echo "The hashes are in $values. Commit and push it, then the services restart with the new accounts."
