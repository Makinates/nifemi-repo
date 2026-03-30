resource "aws_s3_bucket" "nexus-frontend" {
  bucket = "${var.bucket_name}${data.aws_caller_identity.current.account_id}"

  tags = {
    Name        = var.bucket_name
    Environment = var.environment
    Project     = "nexus-frontend"
  }
}

resource "aws_s3_bucket_public_access_block" "public-access-block" {
  bucket                  = aws_s3_bucket.nexus-frontend.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

locals {
  content_types = {
    ".html" = "text/html"
    ".css"  = "text/css"
    ".js"   = "application/javascript"
  }
}


resource "aws_s3_object" "website_files" {
  for_each     = fileset("../website", "**/*")
  bucket       = aws_s3_bucket.nexus-frontend.id
  key          = each.value
  source       = "../website/${each.value}"
  content_type = lookup(local.content_types, regex("\\.[^.]+$", each.value), "application/octet-stream")
  etag         = filemd5("../website/${each.value}")
}

# Add all of this to your aws/main.tf (after your S3 resources)


# ── ORIGIN ACCESS CONTROL ──────────────────────────────────────
resource "aws_cloudfront_origin_access_control" "nexus-oac" {
  name                              = "nexus-frontend-oac"
  description                       = "OAC for Nexus frontend S3 bucket"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}


# ── CLOUDFRONT DISTRIBUTION ────────────────────────────────────
resource "aws_cloudfront_distribution" "frontend" {

  enabled             = true
  default_root_object = "index.html"
  comment             = "Nexus frontend CDN"

  # ── Origin: where CloudFront gets files from ──
  origin {
    domain_name              = aws_s3_bucket.nexus-frontend.bucket_regional_domain_name
    origin_id                = "S3-${aws_s3_bucket.nexus-frontend.id}"
    origin_access_control_id = aws_cloudfront_origin_access_control.nexus-oac.id
  }

  # ── How CloudFront handles requests ──
  default_cache_behavior {
    allowed_methods        = ["GET", "HEAD"]
    cached_methods         = ["GET", "HEAD"]
    target_origin_id       = "S3-${aws_s3_bucket.nexus-frontend.id}"
    viewer_protocol_policy = "redirect-to-https"

    forwarded_values {
      query_string = false

      cookies {
        forward = "none"
      }
    }

    min_ttl     = 0
    default_ttl = 86400
    max_ttl     = 31536000
  }

  # ── Where to distribute ──
  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  # ── TLS certificate ──
  viewer_certificate {
    cloudfront_default_certificate = true
  }

  tags = {
    Name        = "nexus-frontend-cdn"
    Environment = var.environment
    Project     = "nexus-frontend"
  }
}


# ── S3 BUCKET POLICY (allows CloudFront to read) ───────────────
resource "aws_s3_bucket_policy" "nexus-s3-policy" {
  bucket = aws_s3_bucket.nexus-frontend.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowCloudFrontReadOnly"
        Effect = "Allow"
        Principal = {
          Service = "cloudfront.amazonaws.com"
        }
        Action   = "s3:GetObject"
        Resource = "${aws_s3_bucket.nexus-frontend.arn}/*"
        Condition = {
          StringEquals = {
            "AWS:SourceArn" = aws_cloudfront_distribution.frontend.arn
          }
        }
      }
    ]
  })
}