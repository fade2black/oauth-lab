# App runtime: Amazon ECS (Elastic Container Service) runs the app container
# on Fargate, which means AWS runs the servers and we manage only containers.
# This file also holds the firewall rules that connect the load balancer,
# the containers, and the database.

variable "app_desired_count" {
  description = "Number of app containers to run. Until the app pipeline has pushed the first image to ECR, ECS keeps retrying to start them."
  type        = number
  default     = 1
}

# ---------------------------------------------------------------------------
# Firewall rules
# ---------------------------------------------------------------------------

resource "aws_security_group" "app" {
  name        = "litepress-app"
  description = "App containers: traffic from the load balancer only"
  vpc_id      = aws_vpc.main.id
}

# Load balancer -> containers, on the app port.
resource "aws_vpc_security_group_egress_rule" "alb_to_app" {
  security_group_id            = aws_security_group.alb.id
  description                  = "To the app containers"
  referenced_security_group_id = aws_security_group.app.id
  ip_protocol                  = "tcp"
  from_port                    = local.app_port
  to_port                      = local.app_port
}

resource "aws_vpc_security_group_ingress_rule" "app_from_alb" {
  security_group_id            = aws_security_group.app.id
  description                  = "From the load balancer"
  referenced_security_group_id = aws_security_group.alb.id
  ip_protocol                  = "tcp"
  from_port                    = local.app_port
  to_port                      = local.app_port
}

# Containers -> database, on the PostgreSQL port.
resource "aws_vpc_security_group_egress_rule" "app_to_db" {
  security_group_id            = aws_security_group.app.id
  description                  = "To the database"
  referenced_security_group_id = aws_security_group.db.id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}

resource "aws_vpc_security_group_ingress_rule" "db_from_app" {
  security_group_id            = aws_security_group.db.id
  description                  = "From the app containers"
  referenced_security_group_id = aws_security_group.app.id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}

# Containers -> internet over HTTPS: ECR (image pull), Secrets Manager,
# CloudWatch Logs, Cognito (token exchange and signing keys), and the post
# import, which fetches any URL an author gives.
# Accepted (AWS-0104): the import's destinations cannot be listed in advance.
# Only port 443 is open, and the importer blocks SSRF (ssrf_filter). In
# production: the import runs in a separate service with no access to our
# data, and every fetched URL is logged.
#trivy:ignore:AWS-0104:exp:2027-06-01
resource "aws_vpc_security_group_egress_rule" "app_to_https" {
  security_group_id = aws_security_group.app.id
  description       = "HTTPS to AWS services and Cognito"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}

# ---------------------------------------------------------------------------
# Logs
# ---------------------------------------------------------------------------

# The container's output (the Rails log) goes to CloudWatch Logs.
resource "aws_cloudwatch_log_group" "app" {
  name              = "/ecs/litepress"
  retention_in_days = 30
}

# ---------------------------------------------------------------------------
# IAM: the execution role
# ---------------------------------------------------------------------------

# ECS itself uses this role to start the container: pull the image, write
# the logs, and read the app's secrets. It can do nothing else.
#
# There is deliberately no task role: the app code gets no AWS permissions
# at all, so even a server-side request forgery bug that reaches the ECS
# metadata endpoint finds no AWS credentials to steal.

data "aws_iam_policy_document" "ecs_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "ecs_execution" {
  name               = "litepress-ecs-execution"
  assume_role_policy = data.aws_iam_policy_document.ecs_assume.json
}

data "aws_iam_policy_document" "ecs_execution" {
  statement {
    sid       = "EcrLogin"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    sid = "EcrPull"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:BatchGetImage",
      "ecr:GetDownloadUrlForLayer",
    ]
    resources = [aws_ecr_repository.app.arn]
  }

  statement {
    sid       = "WriteLogs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.app.arn}:*"]
  }

  statement {
    sid     = "ReadSecrets"
    actions = ["secretsmanager:GetSecretValue"]
    resources = [
      aws_secretsmanager_secret.secret_key_base.arn,
      aws_secretsmanager_secret.jwt_private_key.arn,
      aws_secretsmanager_secret.cognito.arn,
      aws_db_instance.main.master_user_secret[0].secret_arn,
    ]
  }
}

resource "aws_iam_role_policy" "ecs_execution" {
  name   = "litepress-ecs-execution"
  role   = aws_iam_role.ecs_execution.id
  policy = data.aws_iam_policy_document.ecs_execution.json
}

# ---------------------------------------------------------------------------
# Cluster, task definition, service
# ---------------------------------------------------------------------------

resource "aws_ecs_cluster" "main" {
  name = "litepress"
}

# The image tag the app pipeline (litepress) pushed last. The app pipeline
# is the source of truth for the tag: its build writes the tag here after
# each push (see buildspec.yml), and this file reads it, so the task
# definition always names an image that exists in ECR. OpenTofu creates the
# parameter once with "initial" and never changes the value afterwards.
resource "aws_ssm_parameter" "image_tag" {
  name  = "/litepress/image-tag"
  type  = "String"
  value = "initial"

  lifecycle {
    ignore_changes = [value]
  }
}

# Read on every plan, even with -refresh=false, so the task definition
# below always uses the tag the app pipeline wrote last.
data "aws_ssm_parameter" "image_tag" {
  name = aws_ssm_parameter.image_tag.name
}

# The task definition describes the container: image, size, environment,
# secrets, and logging. Both pipelines register revisions of it: OpenTofu
# when this code or the image tag changes, and the app pipeline with each
# new image. Both use the same settings and the same current image tag.
resource "aws_ecs_task_definition" "app" {
  family                   = "litepress"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = 256 # 0.25 vCPU
  memory                   = 512 # MiB
  execution_role_arn       = aws_iam_role.ecs_execution.arn

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "X86_64"
  }

  container_definitions = jsonencode([
    {
      name      = "app"
      image     = "${aws_ecr_repository.app.repository_url}:${data.aws_ssm_parameter.image_tag.insecure_value}"
      essential = true

      portMappings = [
        { containerPort = local.app_port, protocol = "tcp" },
      ]

      environment = [
        { name = "RAILS_ENV", value = "production" },
        # Read by config/environments/production.rb; "info" is also its default.
        { name = "RAILS_LOG_LEVEL", value = "info" },
        { name = "DATABASE_HOST", value = aws_db_instance.main.address },
      ]

      # ECS reads these from Secrets Manager when the container starts.
      # The database and Cognito secrets are JSON; ":username::" picks one
      # key from it.
      secrets = [
        {
          name      = "SECRET_KEY_BASE"
          valueFrom = aws_secretsmanager_secret.secret_key_base.arn
        },
        {
          name      = "JWT_PRIVATE_KEY"
          valueFrom = aws_secretsmanager_secret.jwt_private_key.arn
        },
        {
          name      = "COGNITO_ISSUER"
          valueFrom = "${aws_secretsmanager_secret.cognito.arn}:issuer::"
        },
        {
          name      = "COGNITO_CLIENT_ID"
          valueFrom = "${aws_secretsmanager_secret.cognito.arn}:client_id::"
        },
        {
          name      = "COGNITO_CLIENT_SECRET"
          valueFrom = "${aws_secretsmanager_secret.cognito.arn}:client_secret::"
        },
        {
          name      = "COGNITO_LOGIN_DOMAIN"
          valueFrom = "${aws_secretsmanager_secret.cognito.arn}:login_domain::"
        },
        {
          name      = "DATABASE_USERNAME"
          valueFrom = "${aws_db_instance.main.master_user_secret[0].secret_arn}:username::"
        },
        {
          name      = "DATABASE_PASSWORD"
          valueFrom = "${aws_db_instance.main.master_user_secret[0].secret_arn}:password::"
        },
      ]

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          awslogs-group         = aws_cloudwatch_log_group.app.name
          awslogs-region        = var.region
          awslogs-stream-prefix = "app"
        }
      }
    },
  ])
}

resource "aws_ecs_service" "app" {
  name            = "litepress"
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.app.arn
  desired_count   = var.app_desired_count
  launch_type     = "FARGATE"

  # When the Cognito settings change (a new user pool), restart the
  # containers so they read the new values from Secrets Manager.
  force_new_deployment = true
  triggers = {
    cognito = sha256(aws_secretsmanager_secret_version.cognito.secret_string)
  }

  # Containers sit in the private app subnets with no public address. They
  # connect out through the NAT gateways, and their firewall admits only the
  # load balancer.
  network_configuration {
    subnets          = aws_subnet.app[*].id
    security_groups  = [aws_security_group.app.id]
    assign_public_ip = false
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.app.arn
    container_name   = "app"
    container_port   = local.app_port
  }

  # Gives Rails time to boot before the load balancer's health checks count.
  health_check_grace_period_seconds = 60

  # If a new version never becomes healthy, ECS rolls back to the last
  # working one.
  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  # No ignore_changes on task_definition: every change OpenTofu makes to
  # the task definition (secrets, environment, size) reaches the service.

  depends_on = [aws_lb_listener.https]
}
