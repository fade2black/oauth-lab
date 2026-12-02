# Load balancer: the public entry point at https://litepress.bayram.link.
# It ends TLS with the ACM certificate, redirects plain HTTP to HTTPS, and
# forwards requests to the app containers. Its firewall admits ports 80 and
# 443 from anywhere; the rule that lets it reach the containers is in ecs.tf.

locals {
  # The port the app container listens on (Puma's default).
  app_port = 3000
}

resource "aws_security_group" "alb" {
  name        = "litepress-alb"
  description = "Load balancer: HTTP and HTTPS from the internet"
  vpc_id      = aws_vpc.main.id
}

resource "aws_vpc_security_group_ingress_rule" "alb_http" {
  security_group_id = aws_security_group.alb.id
  description       = "HTTP from anywhere (redirected to HTTPS)"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
}

resource "aws_vpc_security_group_ingress_rule" "alb_https" {
  security_group_id = aws_security_group.alb.id
  description       = "HTTPS from anywhere"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}

# Accepted (AWS-0053): the load balancer is the site's only public entry
# point by design; the containers and the database stay private.
#trivy:ignore:AWS-0053:exp:2027-06-01
resource "aws_lb" "app" {
  name               = "litepress"
  load_balancer_type = "application"
  internal           = false
  subnets            = aws_subnet.public[*].id
  security_groups    = [aws_security_group.alb.id]

  # Drop requests with malformed headers (a request-smuggling defence).
  drop_invalid_header_fields = true

  # Every request is logged to the log bucket (monitoring.tf).
  access_logs {
    bucket  = aws_s3_bucket.logs.id
    prefix  = "alb"
    enabled = true
  }

  depends_on = [aws_s3_bucket_policy.logs]
}

# The containers the load balancer forwards to. It checks Rails' /up
# endpoint and stops sending traffic to a container that fails it.
resource "aws_lb_target_group" "app" {
  name                 = "litepress"
  port                 = local.app_port
  protocol             = "HTTP"
  target_type          = "ip"
  vpc_id               = aws_vpc.main.id
  deregistration_delay = 30

  health_check {
    path    = "/up"
    matcher = "200"
  }
}

# Port 80: answers every request with a permanent redirect to HTTPS.
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.app.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type = "redirect"

    redirect {
      protocol    = "HTTPS"
      port        = "443"
      status_code = "HTTP_301"
    }
  }
}

# Port 443: TLS 1.2 and 1.3 only, with the validated certificate.
resource "aws_lb_listener" "https" {
  load_balancer_arn = aws_lb.app.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-Res-2021-06" # AEAD ciphers only, no CBC
  certificate_arn   = aws_acm_certificate_validation.app.certificate_arn

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app.arn
  }
}

# litepress.bayram.link points at the load balancer.
resource "aws_route53_record" "app" {
  zone_id = data.aws_route53_zone.main.zone_id
  name    = local.app_domain
  type    = "A"

  alias {
    name                   = aws_lb.app.dns_name
    zone_id                = aws_lb.app.zone_id
    evaluate_target_health = true
  }
}

output "app_url" {
  description = "Public URL of the app."
  value       = "https://${local.app_domain}"
}
