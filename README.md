# Phoebus service chart

Chart to run phoebus services:

- *save-and-restore* 
- *scan-server* 

- alarm-config-logger   *needs kafka* **not yet supported**
- alarm-logger *needs kafka* **not yet supported**
- alarm-server *needs kafka* **not yet supported**
- archive-engine **not yet supported**


## Private Git repositories

The clone init container of the channelfinder feeder can authenticate in two ways, which combine:

| Value                    | Secret keys                                   | Tokens            |
|--------------------------|-----------------------------------------------|-------------------|
| `epik8s_secrets`         | `git_token` (+ `id_rsa`, `id_rsa.pub`)        | one per host      |
| `git_credentials_secret` | `gitconfig` + one token file per key          | one per URL prefix |

With `git_credentials_secret` set, the Secret is mounted (optional) at
`/etc/git-credentials` and the clone script runs
`git config --global include.path /etc/git-credentials/gitconfig`, so each URL
prefix (e.g. `https://baltig.infn.it/lnf-da-control`) uses its own token,
submodules included. URLs matching no prefix fall back to `git_token`.
Unset, the rendered manifests are unchanged.

Secret format, creation script and rollout: [epik8s-platform docs/git-credentials.md](https://github.com/infn-epics/epik8s-platform/blob/main/docs/git-credentials.md).

## Accounts of Olog, Save & Restore and ChannelFinder

By default these services accept Phoebus's example accounts, whose passwords are public: whoever knows them
can write in the logbook, change snapshots, restore values to the machine and change or delete channels. To close them on a beamline:

```yaml
# olog
olog:
  exampleAccounts: false
  extraUsers:
    - {uid: epik8s-dashboard, passwordHash: "…", description: Dashboard, groups: [olog-logs]}
    - {uid: logbook-jobs, passwordHash: "…", description: Backup and ARGUS upload, groups: []}
ologBackup:                       # used by the backup and by argusUpload
  username: logbook-jobs
  passwordSecret: {name: olog-jobs}
# saveandrestore
saveandrestore:
  exampleAccounts: false
  accounts:
    admin: {secret: dashboard-saverestore}
# channelfinder
channelfinder:
  exampleAccounts: false          # the service and its feeder take the password from the Secret
  passwordSecret: {name: channelfinder-feeder}
```

`tools/service-accounts.sh` makes the passwords and the Secrets, and fills in the hashes. Save & Restore always
has its four example accounts; those without a Secret get a random password at every start, unknown to all.
ChannelFinder keeps only the feeder's account, under its present name (`channelfinder.user`), because that
account owns the channels; reading stays possible without an account.
Sign-in with INFN AAI (`oauth2`) is not affected. Before you close them, look for desktop Phoebus settings and
jobs that still use an example account.

## Olog → ARGUS Knowledge Hub

With `phoebusservice: olog` and `argusUpload.enabled: true`, the CronJob `<release>-argus-upload` sends
the Olog entries of the last `argusUpload.lookbackDays` (default 2) to ARGUS Knowledge Hub every night,
where each becomes a Logbook Entry document of the facility's workspace. Re-sending is safe: unchanged
entries are left alone and edited ones become new revisions.

| Value | Meaning |
|---|---|
| `argusUpload.url` | the ARGUS API, e.g. `https://argus-hub-api.example.org` (required) |
| `argusUpload.facility` | the logbook's name in ARGUS (default: the beamline/namespace) |
| `argusUpload.entryUrl` | where a person opens an entry, with `{id}` |
| `argusUpload.tokenSecret` | the Secret holding the robot token (default `argus-olog-upload`, key `token`) |
| `argusUpload.all` | `true` for one run to send the whole history |
| `argusUpload.schedule` | default `30 1 * * *` |

The token is an ARGUS robot token of the facility's workspace (*Daily logbook upload* preset), created by
hand, never committed:

```bash
kubectl -n <beamline> create secret generic argus-olog-upload --from-literal=token='argus_bot_…'
```

The job honours `https_proxy`/`http_proxy` and reaches the facility's Olog directly. The script,
`files/olog_to_argus.py`, is a copy of `tools/olog-to-argus/olog_to_argus.py` in the ARGUS repository.
