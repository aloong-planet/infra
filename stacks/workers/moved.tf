# agentshed's download count Worker was declared alone before JustSnap had one.
# These blocks move its resources in the state instead of replacing them:
# replacing would delete the Worker and its Cron Trigger and create them again.
#
# Once applied they change nothing. Keep them: a state snapshot from history/
# taken before the move still has the old addresses.

moved {
  from = cloudflare_workers_script.download_count
  to   = cloudflare_workers_script.download_count["agentshed"]
}

moved {
  from = cloudflare_workers_cron_trigger.download_count
  to   = cloudflare_workers_cron_trigger.download_count["agentshed"]
}

moved {
  from = cloudflare_workers_script_subdomain.download_count
  to   = cloudflare_workers_script_subdomain.download_count["agentshed"]
}
