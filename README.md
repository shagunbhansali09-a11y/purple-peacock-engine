# purple-peacock-engine

Public runner for a private Android crawler. This repo holds only scripts and the workflow; it holds
no data. A run fetches the app and its job list from a private repo with
`PRIVATE_REPO_TOKEN`, crawls on a virtual phone, and writes results back to the private repo.
Nothing sensitive is committed, logged or uploaded as an artifact here.

Locations are crawled one at a time. Before each one the phone's GPS is moved to that place; a location
without coordinates is skipped and listed in the results.

Start: Actions > Crawl > Run workflow. There is no schedule.

The crawl goes out through the owner's home PC (Tailscale exit node); without it the run stops.

Secrets: `PRIVATE_REPO_TOKEN` (only the private repo, Contents read and write),
`TS_OIDC_CLIENT_ID`, `TS_OIDC_AUDIENCE`, `TS_EXIT_NODE`. Each run starts a
fresh phone and uses the shopping app without an account.
