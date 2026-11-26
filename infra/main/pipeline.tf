# App pipeline (AWS CodePipeline).
#
# The app pipeline creates no AWS resources. It builds a new Docker image of
# our Rails code, pushes it to the existing ECR repository, and tells the
# existing ECS service to run it. The VPC, the database and Cognito stay
# untouched. (The infrastructure pipeline in infra/pipeline/ is the one that
# creates, changes or deletes AWS resources.) The infrastructure pipeline
# builds the house; the app pipeline moves new furniture into it.
#
# Every push to the branch runs
#   Source: CodePipeline fetches the commit from GitHub through a
#           CodeConnections connection;
#   Build:  CodeBuild runs buildspec.yml (bin/ci, then builds the image and
#           pushes it to ECR);
#   Deploy: CodePipeline tells ECS to run the new image.
#
# The GitHub connection belongs to infra/pipeline/; this file only looks it
# up by name.

variable "github_repository" {
  description = "GitHub repository the pipeline builds, as owner/name."
  type        = string
  default     = "fade2black/oauth-lab"
}

variable "github_branch" {
  description = "Branch whose pushes start the pipeline."
  type        = string
  default     = "baseline"
}

data "aws_codestarconnections_connection" "github" {
  name = "litepress-github"
}

# ---------------------------------------------------------------------------
# Artifact bucket: CodePipeline passes files between stages through it
# ---------------------------------------------------------------------------

# Accepted (AWS-0132): the bucket holds only the source and build output, no
# secrets; public access is blocked and files expire after 30 days.
#trivy:ignore:AWS-0132:exp:2027-06-01
resource "aws_s3_bucket" "pipeline" {
  bucket        = "litepress-pipeline-${local.account_id}"
  force_destroy = true
}

resource "aws_s3_bucket_ownership_controls" "pipeline" {
  bucket = aws_s3_bucket.pipeline.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_public_access_block" "pipeline" {
  bucket = aws_s3_bucket.pipeline.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "pipeline" {
  bucket = aws_s3_bucket.pipeline.id

  rule {
    id     = "expire-artifacts"
    status = "Enabled"

    filter {}

    expiration {
      days = 30
    }
  }
}

# ---------------------------------------------------------------------------
# CodeBuild
# ---------------------------------------------------------------------------

resource "aws_cloudwatch_log_group" "build" {
  name              = "/codebuild/litepress"
  retention_in_days = 30
}

data "aws_iam_policy_document" "codebuild_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["codebuild.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "codebuild" {
  name               = "litepress-codebuild"
  assume_role_policy = data.aws_iam_policy_document.codebuild_assume.json
}

# CodeBuild may write its log, read and write pipeline artifacts, and push
# images to our repository. Nothing else.
data "aws_iam_policy_document" "codebuild" {
  statement {
    sid       = "WriteLogs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.build.arn}:*"]
  }

  statement {
    sid       = "Artifacts"
    actions   = ["s3:GetObject", "s3:GetObjectVersion", "s3:PutObject", "s3:GetBucketAcl", "s3:GetBucketLocation"]
    resources = [aws_s3_bucket.pipeline.arn, "${aws_s3_bucket.pipeline.arn}/*"]
  }

  statement {
    sid = "EcrLogin"
    actions = [
      "ecr:GetAuthorizationToken",
      # Logging in to the ECR Public mirror, in case anonymous pulls are
      # rate-limited.
      "ecr-public:GetAuthorizationToken",
      "sts:GetServiceBearerToken",
    ]
    resources = ["*"]
  }

  statement {
    sid = "EcrPush"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:BatchGetImage",
      "ecr:GetDownloadUrlForLayer",
      "ecr:InitiateLayerUpload",
      "ecr:UploadLayerPart",
      "ecr:CompleteLayerUpload",
      "ecr:PutImage",
    ]
    resources = [aws_ecr_repository.app.arn]
  }

  # Records the pushed image tag for the infrastructure pipeline (ecs.tf).
  statement {
    sid       = "WriteImageTag"
    actions   = ["ssm:PutParameter"]
    resources = [aws_ssm_parameter.image_tag.arn]
  }
}

resource "aws_iam_role_policy" "codebuild" {
  name   = "litepress-codebuild"
  role   = aws_iam_role.codebuild.id
  policy = data.aws_iam_policy_document.codebuild.json
}

resource "aws_codebuild_project" "app" {
  name          = "litepress"
  service_role  = aws_iam_role.codebuild.arn
  build_timeout = 30 # minutes

  source {
    type      = "CODEPIPELINE"
    buildspec = "buildspec.yml"
  }

  artifacts {
    type = "CODEPIPELINE"
  }

  environment {
    type         = "LINUX_CONTAINER"
    compute_type = "BUILD_GENERAL1_SMALL"
    image        = "aws/codebuild/amazonlinux-x86_64-standard:5.0"

    # Needed to run Docker inside the build (test database, image build).
    privileged_mode = true

    environment_variable {
      name  = "ECR_REPOSITORY_URL"
      value = aws_ecr_repository.app.repository_url
    }

    environment_variable {
      name  = "IMAGE_TAG_PARAMETER"
      value = aws_ssm_parameter.image_tag.name
    }
  }

  logs_config {
    cloudwatch_logs {
      group_name = aws_cloudwatch_log_group.build.name
    }
  }
}

# ---------------------------------------------------------------------------
# CodePipeline
# ---------------------------------------------------------------------------

data "aws_iam_policy_document" "codepipeline_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["codepipeline.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "codepipeline" {
  name               = "litepress-codepipeline"
  assume_role_policy = data.aws_iam_policy_document.codepipeline_assume.json
}

# CodePipeline may use the GitHub connection, pass artifacts, start our
# CodeBuild project, and deploy a new task definition to our ECS service.
data "aws_iam_policy_document" "codepipeline" {
  statement {
    sid       = "GitHub"
    actions   = ["codeconnections:UseConnection", "codestar-connections:UseConnection"]
    resources = [data.aws_codestarconnections_connection.github.arn]
  }

  statement {
    sid       = "Artifacts"
    actions   = ["s3:GetObject", "s3:GetObjectVersion", "s3:PutObject", "s3:GetBucketVersioning"]
    resources = [aws_s3_bucket.pipeline.arn, "${aws_s3_bucket.pipeline.arn}/*"]
  }

  statement {
    sid       = "Build"
    actions   = ["codebuild:StartBuild", "codebuild:BatchGetBuilds"]
    resources = [aws_codebuild_project.app.arn]
  }

  statement {
    sid       = "DeployService"
    actions   = ["ecs:DescribeServices", "ecs:UpdateService"]
    resources = [aws_ecs_service.app.id]
  }

  # These ECS actions do not support resource-level permissions.
  statement {
    sid = "DeployTaskDefinition"
    actions = [
      "ecs:DescribeTaskDefinition",
      "ecs:RegisterTaskDefinition",
      "ecs:DescribeTasks",
      "ecs:ListTasks",
      "ecs:TagResource",
    ]
    resources = ["*"]
  }

  # The new task definition revision uses the execution role, so CodePipeline
  # must be allowed to hand that role to ECS, and to nothing else.
  statement {
    sid       = "PassExecutionRole"
    actions   = ["iam:PassRole"]
    resources = [aws_iam_role.ecs_execution.arn]

    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["ecs-tasks.amazonaws.com"]
    }
  }
}

resource "aws_iam_role_policy" "codepipeline" {
  name   = "litepress-codepipeline"
  role   = aws_iam_role.codepipeline.id
  policy = data.aws_iam_policy_document.codepipeline.json
}

resource "aws_codepipeline" "app" {
  name          = "litepress"
  pipeline_type = "V2"
  role_arn      = aws_iam_role.codepipeline.arn

  artifact_store {
    type     = "S3"
    location = aws_s3_bucket.pipeline.bucket
  }

  stage {
    name = "Source"

    action {
      name             = "GitHub"
      category         = "Source"
      owner            = "AWS"
      provider         = "CodeStarSourceConnection"
      version          = "1"
      output_artifacts = ["source"]

      configuration = {
        ConnectionArn    = data.aws_codestarconnections_connection.github.arn
        FullRepositoryId = var.github_repository
        BranchName       = var.github_branch
        DetectChanges    = "true"
      }
    }
  }

  stage {
    name = "Build"

    action {
      name             = "TestAndBuild"
      category         = "Build"
      owner            = "AWS"
      provider         = "CodeBuild"
      version          = "1"
      input_artifacts  = ["source"]
      output_artifacts = ["image"]

      configuration = {
        ProjectName = aws_codebuild_project.app.name
      }
    }
  }

  stage {
    name = "Deploy"

    action {
      name            = "ECS"
      category        = "Deploy"
      owner           = "AWS"
      provider        = "ECS"
      version         = "1"
      input_artifacts = ["image"]

      configuration = {
        ClusterName = aws_ecs_cluster.main.name
        ServiceName = aws_ecs_service.app.name
        FileName    = "imagedefinitions.json"
      }
    }
  }
}
