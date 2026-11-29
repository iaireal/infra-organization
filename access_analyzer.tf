# IAM Access Analyzer for the whole organization.
#
# The analyzer looks at resource policies (S3 buckets, IAM roles, KMS keys,
# Lambda functions, secrets and others) in every account and reports each
# resource that can be reached from outside the organization. This kind of
# analyzer, external access, is free.
#
# It is administered from the security account, not the management account,
# so the findings are read where the security tooling lives.

resource "aws_organizations_delegated_administrator" "access_analyzer" {
  account_id        = local.security_account_id
  service_principal = "access-analyzer.amazonaws.com"

  # Needs trusted access for access-analyzer.amazonaws.com on the organization.
  depends_on = [aws_organizations_organization.this]
}

# The role Access Analyzer uses to read the organization's list of accounts.
# AWS creates it by itself when an analyzer is created in the management
# account. Here the analyzer lives in the security account, so the role has to
# be created in the management account explicitly, or creating the analyzer
# fails.
resource "aws_iam_service_linked_role" "access_analyzer" {
  aws_service_name = "access-analyzer.amazonaws.com"
}

resource "aws_accessanalyzer_analyzer" "organization" {
  provider = aws.security

  analyzer_name = "iaireal-organization"
  type          = "ORGANIZATION"

  depends_on = [
    aws_organizations_delegated_administrator.access_analyzer,
    aws_iam_service_linked_role.access_analyzer,
  ]
}
