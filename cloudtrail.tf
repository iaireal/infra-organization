# Audit logging for the whole organization.
#
# One organization trail, created in the management account, records the
# management events (who called which AWS API, when, from where) of every
# account. The log files are delivered to a bucket in the log archive account,
# so nobody working in a workload account can alter or delete them.

locals {
  trail_name = "iaireal-organization"

  # Built by hand, not read from the trail, because the bucket policy must
  # exist before the trail does.
  trail_arn = "arn:aws:cloudtrail:us-east-1:${var.management_account_id}:trail/${local.trail_name}"

  cloudtrail_bucket_name = "iaireal-cloudtrail-logs-${local.log_archive_account_id}"
}

# --- The bucket, in the log archive account ---------------------------------

resource "aws_s3_bucket" "cloudtrail_logs" {
  provider = aws.log_archive

  bucket = local.cloudtrail_bucket_name

  lifecycle {
    prevent_destroy = true
  }
}

# Versioning keeps a log file recoverable if it is overwritten or deleted.
resource "aws_s3_bucket_versioning" "cloudtrail_logs" {
  provider = aws.log_archive

  bucket = aws_s3_bucket.cloudtrail_logs.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "cloudtrail_logs" {
  provider = aws.log_archive

  bucket = aws_s3_bucket.cloudtrail_logs.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "cloudtrail_logs" {
  provider = aws.log_archive

  bucket = aws_s3_bucket.cloudtrail_logs.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "cloudtrail_logs" {
  provider = aws.log_archive

  bucket = aws_s3_bucket.cloudtrail_logs.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

# Keep log files for var.cloudtrail_log_retention_days, then expire them.
resource "aws_s3_bucket_lifecycle_configuration" "cloudtrail_logs" {
  provider = aws.log_archive

  bucket = aws_s3_bucket.cloudtrail_logs.id

  rule {
    id     = "expire-old-logs"
    status = "Enabled"

    filter {}

    expiration {
      days = var.cloudtrail_log_retention_days
    }

    noncurrent_version_expiration {
      noncurrent_days = 30
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  depends_on = [aws_s3_bucket_versioning.cloudtrail_logs]
}

# Only this organization's trail may write to the bucket, and only under the
# two folders CloudTrail uses: one named after the management account and one
# named after the organization.
data "aws_iam_policy_document" "cloudtrail_logs" {
  provider = aws.log_archive

  statement {
    sid       = "CloudTrailReadsTheBucketAcl"
    effect    = "Allow"
    actions   = ["s3:GetBucketAcl"]
    resources = [aws_s3_bucket.cloudtrail_logs.arn]

    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceArn"
      values   = [local.trail_arn]
    }
  }

  statement {
    sid     = "CloudTrailWritesLogFiles"
    effect  = "Allow"
    actions = ["s3:PutObject"]

    resources = [
      "${aws_s3_bucket.cloudtrail_logs.arn}/AWSLogs/${var.management_account_id}/*",
      "${aws_s3_bucket.cloudtrail_logs.arn}/AWSLogs/${aws_organizations_organization.this.id}/*",
    ]

    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceArn"
      values   = [local.trail_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "s3:x-amz-acl"
      values   = ["bucket-owner-full-control"]
    }
  }

  statement {
    sid     = "DenyInsecureTransport"
    effect  = "Deny"
    actions = ["s3:*"]

    resources = [
      aws_s3_bucket.cloudtrail_logs.arn,
      "${aws_s3_bucket.cloudtrail_logs.arn}/*",
    ]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "cloudtrail_logs" {
  provider = aws.log_archive

  bucket = aws_s3_bucket.cloudtrail_logs.id
  policy = data.aws_iam_policy_document.cloudtrail_logs.json

  depends_on = [aws_s3_bucket_public_access_block.cloudtrail_logs]
}

# --- The trail, in the management account -----------------------------------

resource "aws_cloudtrail" "organization" {
  name           = local.trail_name
  s3_bucket_name = aws_s3_bucket.cloudtrail_logs.id

  # Covers every account in the organization, including ones added later.
  is_organization_trail = true

  # Records all regions, so activity in a region the project does not use is
  # still seen, and includes global services such as IAM.
  is_multi_region_trail         = true
  include_global_service_events = true

  # CloudTrail signs a digest of the log files every hour, which makes it
  # possible to prove later that no file was changed or removed.
  enable_log_file_validation = true

  depends_on = [
    # Needs trusted access for cloudtrail.amazonaws.com on the organization.
    aws_organizations_organization.this,
    # CloudTrail checks that it can write to the bucket when the trail is created.
    aws_s3_bucket_policy.cloudtrail_logs,
  ]
}
