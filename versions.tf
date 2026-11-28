terraform {
  # 1.10 introduced S3 native state locking (use_lockfile).
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  # State and its lock file live in the same S3 bucket. The lock is a
  # `<key>.tflock` object written with an S3 conditional write, so no DynamoDB
  # table is needed. The bucket itself is managed in state_bucket.tf.
  #
  # The bucket name contains the AWS account ID, so it is not written here. It
  # is passed at init time: terraform init -backend-config="bucket=<name>".
  # `task init` does this.
  backend "s3" {
    key          = "infra-organization/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}

locals {
  default_tags = {
    Project   = "iaireal"
    ManagedBy = "terraform"
    Repo      = "infra-organization"
  }
}

provider "aws" {
  region = "us-east-1"

  # Refuse to run against any account other than the management account.
  allowed_account_ids = [var.management_account_id]

  default_tags {
    tags = local.default_tags
  }
}

# The two providers below reach into a member account. They start from the
# management account's credentials and assume OrganizationAccountAccessRole,
# the role every member account is created with (see organization.tf).

# For the audit log bucket, see cloudtrail.tf.
provider "aws" {
  alias  = "log_archive"
  region = "us-east-1"

  allowed_account_ids = [local.log_archive_account_id]

  assume_role {
    role_arn = "arn:aws:iam::${local.log_archive_account_id}:role/OrganizationAccountAccessRole"
  }

  default_tags {
    tags = local.default_tags
  }
}

# For the organization's access analyzer, see access_analyzer.tf.
provider "aws" {
  alias  = "security"
  region = "us-east-1"

  allowed_account_ids = [local.security_account_id]

  assume_role {
    role_arn = "arn:aws:iam::${local.security_account_id}:role/OrganizationAccountAccessRole"
  }

  default_tags {
    tags = local.default_tags
  }
}
