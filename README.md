# purple-peacock-engine

Public runner for a private Android app. This repo holds only the workflow: no source, no data.
The `build` workflow (manual) checks out the private repo with the `PRIVATE_REPO_TOKEN` secret,
builds a debug APK and saves it as a release in the private repo. Build output is kept out of the
public log, and nothing is uploaded here.

Setup: add `PRIVATE_REPO_TOKEN` (fine-grained token, only the private repo, Contents: read and write)
under Settings > Secrets and variables > Actions.

Each build is signed with a fresh debug key, so uninstall the old APK before installing a new one.
