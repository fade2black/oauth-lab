# DNS and TLS: looks up the existing bayram.link zone in Route 53 and creates
# the TLS certificate for litepress.bayram.link in AWS Certificate Manager
# (ACM). ACM proves we own the domain through a DNS record that OpenTofu adds
# to the zone, and renews the certificate on its own. The record that points
# litepress.bayram.link at the load balancer is in alb.tf.

locals {
  app_domain = "litepress.bayram.link"
}

# The hosted zone already exists (it came with the domain)
# OpenTofu only reads it.
data "aws_route53_zone" "main" {
  name         = "bayram.link"
  private_zone = false
}

resource "aws_acm_certificate" "app" {
  domain_name       = local.app_domain
  validation_method = "DNS"

  # When the certificate must be replaced, create the new one before
  # deleting the old one, so the load balancer is never without one.
  lifecycle {
    create_before_destroy = true
  }
}

# The DNS record ACM asks for to prove we own the domain.
resource "aws_route53_record" "cert_validation" {
  for_each = {
    for option in aws_acm_certificate.app.domain_validation_options :
    option.domain_name => option
  }

  zone_id         = data.aws_route53_zone.main.zone_id
  name            = each.value.resource_record_name
  type            = each.value.resource_record_type
  records         = [each.value.resource_record_value]
  ttl             = 60
  allow_overwrite = true
}

# Waits until ACM has checked the record and issued the certificate.
resource "aws_acm_certificate_validation" "app" {
  certificate_arn         = aws_acm_certificate.app.arn
  validation_record_fqdns = [for record in aws_route53_record.cert_validation : record.fqdn]
}

# CAA: only Amazon may issue certificates for the app's domain.
resource "aws_route53_record" "caa" {
  zone_id = data.aws_route53_zone.main.zone_id
  name    = local.app_domain
  type    = "CAA"
  ttl     = 300
  records = ["0 issue \"amazon.com\""]
}
