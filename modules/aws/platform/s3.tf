resource "aws_s3_bucket" "indexes" {
  count  = var.enable_telemetry ? 1 : 0
  bucket = local.bucket_name
  tags   = local.tags

  # Quickwit indexes/segments are only useful while the cluster is alive.
  # Without force_destroy, `terraform destroy` fails with BucketNotEmpty
  # after every other resource has been torn down — leaving the customer
  # to empty the bucket by hand and re-run destroy.
  force_destroy = true
}

resource "aws_s3_bucket_ownership_controls" "indexes" {
  count  = var.enable_telemetry ? 1 : 0
  bucket = aws_s3_bucket.indexes[0].id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_public_access_block" "indexes" {
  count  = var.enable_telemetry ? 1 : 0
  bucket = aws_s3_bucket.indexes[0].id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

moved {
  from = aws_s3_bucket.indexes
  to   = aws_s3_bucket.indexes[0]
}

moved {
  from = aws_s3_bucket_ownership_controls.indexes
  to   = aws_s3_bucket_ownership_controls.indexes[0]
}

moved {
  from = aws_s3_bucket_public_access_block.indexes
  to   = aws_s3_bucket_public_access_block.indexes[0]
}

# Memory attachments (memory_attach_file: screenshots, PDFs, log exports).
# Separate bucket from indexes — different lifecycle and ops blast radius.
# Created only with attachments_enabled; toko-mcp runs without attachments
# otherwise.
resource "aws_s3_bucket" "attachments" {
  count  = var.attachments_enabled ? 1 : 0
  bucket = local.attachments_bucket_name
  tags   = local.tags

  # Same reasoning as aws_s3_bucket.indexes — attachments don't outlive the
  # cluster, and force_destroy lets `terraform destroy` reclaim them cleanly.
  force_destroy = true
}

resource "aws_s3_bucket_ownership_controls" "attachments" {
  count  = var.attachments_enabled ? 1 : 0
  bucket = aws_s3_bucket.attachments[0].id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_public_access_block" "attachments" {
  count  = var.attachments_enabled ? 1 : 0
  bucket = aws_s3_bucket.attachments[0].id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "attachments" {
  count  = var.attachments_enabled ? 1 : 0
  bucket = aws_s3_bucket.attachments[0].id

  # Abort incomplete uploads so leftover parts stop accruing storage charges.
  rule {
    id     = "abort-incomplete-multipart-uploads"
    status = "Enabled"

    # Apply to all objects (empty filter); provider 5.x requires filter/prefix.
    filter {}

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  # NOTE: deliberately no object-expiration rule. Attachment lifetime should
  # track the owning memory's lifetime (delete when the memory is deleted),
  # not a wall-clock TTL — a blanket expiration would orphan attachments still
  # referenced by live memories.
}

# Installs created before the bucket became optional hold these at the
# unindexed address; with attachments_enabled they map to index 0.
moved {
  from = aws_s3_bucket.attachments
  to   = aws_s3_bucket.attachments[0]
}

moved {
  from = aws_s3_bucket_ownership_controls.attachments
  to   = aws_s3_bucket_ownership_controls.attachments[0]
}

moved {
  from = aws_s3_bucket_public_access_block.attachments
  to   = aws_s3_bucket_public_access_block.attachments[0]
}

moved {
  from = aws_s3_bucket_lifecycle_configuration.attachments
  to   = aws_s3_bucket_lifecycle_configuration.attachments[0]
}
