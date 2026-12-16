# agentshed's download count Worker at the addresses it had before JustSnap had
# one (moved.tf). Only tests/download-count.tftest.hcl uses this: it stands for
# the state a first apply of the two Workers starts from.

terraform {
  required_providers {
    cloudflare = {
      source = "cloudflare/cloudflare"
    }
  }
}

variable "cloudflare_account_id" {
  type = string
}

resource "cloudflare_workers_script" "download_count" {
  account_id  = var.cloudflare_account_id
  script_name = "agentshed-download-count"
  main_module = "download-count-worker.mjs"
  content     = "export default {}\n"
}

resource "cloudflare_workers_cron_trigger" "download_count" {
  account_id  = var.cloudflare_account_id
  script_name = cloudflare_workers_script.download_count.script_name
  schedules   = [{ cron = "31 * * * *" }]
}

resource "cloudflare_workers_script_subdomain" "download_count" {
  account_id       = var.cloudflare_account_id
  script_name      = cloudflare_workers_script.download_count.script_name
  enabled          = false
  previews_enabled = false
}

output "ids" {
  value = {
    script      = cloudflare_workers_script.download_count.id
    cron        = cloudflare_workers_cron_trigger.download_count.id
    workers_dev = cloudflare_workers_script_subdomain.download_count.id
  }
}
