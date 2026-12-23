# purple-peacock-engine

Public runner for a private Android crawler. This repo holds only scripts and the workflow; it holds
no data. A run fetches the app, its job list and the saved phone from a private repo with
`PRIVATE_REPO_TOKEN`, crawls on a virtual phone, and writes results back to the private repo.
Nothing sensitive is committed, logged or uploaded as an artifact here.

Start: Actions > Crawl > Run workflow. There is no schedule.

Secrets: `PRIVATE_REPO_TOKEN` (only the private repo, Contents read and write) and
`PHONE_STATE_KEY` (any long password; encrypts the saved phone).
