locals {
  # Must match the name computed in Taskfile.yml.
  state_bucket_name = "iaireal-terraform-state-${var.management_account_id}"

  # The two security accounts, which hold resources of their own (see
  # cloudtrail.tf and access_analyzer.tf).
  log_archive_account_id = aws_organizations_account.this[var.log_archive_account_name].id
  security_account_id    = aws_organizations_account.this[var.security_account_name].id

  # The only region the project uses. The region guardrail denies all others.
  allowed_regions = ["us-east-1"]
}
