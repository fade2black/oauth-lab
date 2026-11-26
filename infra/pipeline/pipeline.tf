# Infrastructure pipeline (AWS CodePipeline).
#
# The infrastructure pipeline runs tofu apply. It creates, changes or
# deletes AWS resources: the VPC, RDS, Cognito, IAM roles, and also the app
# pipeline itself (infra/main/pipeline.tf). (The app pipeline only builds a
# new Docker image of our Rails code and tells the existing ECS service to
# run it.) The infrastructure pipeline builds the house; the app pipeline
# moves new furniture into it.
#
# Every push that changes infra/main/ runs
#   Source:   CodePipeline fetches the commit from GitHub;
#   Plan:     CodeBuild runs tofu plan with a read-only role, without
#             refreshing, and saves the (OpenTofu-encrypted) plan;
#   Approval: a person reads the plan in the Plan build log and approves or
#             rejects it in the console;
#   Apply:    CodeBuild applies exactly the approved plan with the apply role.
#
# The build steps are written here, not in the repository, so a pushed
# commit cannot change what Plan and Apply run. The apply role is denied any
# change to this pipeline, its roles, the state bucket, and the state key, so
# the pipeline can never widen its own permissions.
#
# This file also holds the GitHub connection, which infra/main/ looks up by
# name. It is created in PENDING state; an administrator approves it once in
# the AWS console (Developer Tools > Settings > Connections).

variable "github_repository" {
  description = "GitHub repository the pipelines build, as owner/name."
  type        = string
  default     = "fade2black/oauth-lab"
}

variable "github_branch" {
  description = "Branch whose pushes start the pipelines."
  type        = string
  default     = "baseline"
}

variable "alert_email" {
  description = "Email address for alerts, passed on to infra/main/. Not stored in the code; pass it with -var or the TF_VAR_alert_email environment variable."
  type        = string
}

locals {
  account_id    = data.aws_caller_identity.current.account_id
  pipeline_name = "litepress-infra"

  # CodeBuild images do not include OpenTofu. Both builds download the
  # pinned release and check it against its official SHA-256 checksum.
  install_tofu = [
    "curl -sSfLo /tmp/tofu.zip https://github.com/opentofu/opentofu/releases/download/v1.13.9/tofu_1.13.9_linux_amd64.zip",
    "echo 'bc44eb6b06446ba83bd4072114891987f590f66cca712737a7f1147c50c539ce  /tmp/tofu.zip' | sha256sum -c -",
    "unzip -q /tmp/tofu.zip tofu -d /usr/local/bin",
  ]
}

data "aws_caller_identity" "current" {}

data "aws_kms_alias" "state" {
  name = local.state_kms_key
}

resource "aws_codestarconnections_connection" "github" {
  name          = "litepress-github"
  provider_type = "GitHub"
}

# ---------------------------------------------------------------------------
# Artifact bucket: CodePipeline passes the source and the plan through it
# ---------------------------------------------------------------------------

# Accepted (AWS-0132): the only sensitive file here, the saved plan, is
# already encrypted by OpenTofu with the state CMK (infra/main/main.tf).
#trivy:ignore:AWS-0132:exp:2027-06-01
resource "aws_s3_bucket" "artifacts" {
  bucket        = "litepress-infra-pipeline-${local.account_id}"
  force_destroy = true
}

resource "aws_s3_bucket_ownership_controls" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_public_access_block" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id

  rule {
    id     = "expire-artifacts"
    status = "Enabled"

    filter {}

    expiration {
      days = 30
    }
  }
}

resource "aws_cloudwatch_log_group" "builds" {
  name              = "/codebuild/litepress-infra"
  retention_in_days = 30
}

# ---------------------------------------------------------------------------
# IAM: what both builds need (logs, artifacts, the infra/main state)
# ---------------------------------------------------------------------------

data "aws_iam_policy_document" "codebuild_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["codebuild.amazonaws.com"]
    }
  }
}

data "aws_iam_policy_document" "build_common" {
  statement {
    sid       = "WriteLogs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.builds.arn}:*"]
  }

  statement {
    sid       = "Artifacts"
    actions   = ["s3:GetObject", "s3:GetObjectVersion", "s3:PutObject", "s3:GetBucketAcl", "s3:GetBucketLocation"]
    resources = [aws_s3_bucket.artifacts.arn, "${aws_s3_bucket.artifacts.arn}/*"]
  }

  # Only the infra/main state and its lock file, not the other states.
  statement {
    sid       = "StateList"
    actions   = ["s3:ListBucket"]
    resources = ["arn:aws:s3:::${local.state_bucket}"]
  }

  statement {
    sid       = "StateReadWrite"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["arn:aws:s3:::${local.state_bucket}/main/*"]
  }

  # Using the KMS key: S3 encryption of the state, and OpenTofu's own
  # encryption of the state and the plan.
  statement {
    sid       = "StateKey"
    actions   = ["kms:Decrypt", "kms:Encrypt", "kms:GenerateDataKey"]
    resources = [data.aws_kms_alias.state.target_key_arn]
  }
}

# ---------------------------------------------------------------------------
# IAM: the plan role (read-only)
# ---------------------------------------------------------------------------

resource "aws_iam_role" "plan" {
  name               = "litepress-infra-plan"
  assume_role_policy = data.aws_iam_policy_document.codebuild_assume.json
}

resource "aws_iam_role_policy_attachment" "plan_read_only" {
  role       = aws_iam_role.plan.name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}

resource "aws_iam_role_policy" "plan" {
  name   = "litepress-infra-plan"
  role   = aws_iam_role.plan.id
  policy = data.aws_iam_policy_document.build_common.json
}

# ---------------------------------------------------------------------------
# IAM: the apply role
# ---------------------------------------------------------------------------

resource "aws_iam_role" "apply" {
  name               = "litepress-infra-apply"
  assume_role_policy = data.aws_iam_policy_document.codebuild_assume.json
}

# PowerUserAccess: everything except IAM. IAM is granted below, narrowly.
resource "aws_iam_role_policy_attachment" "apply_power_user" {
  role       = aws_iam_role.apply.name
  policy_arn = "arn:aws:iam::aws:policy/PowerUserAccess"
}

data "aws_iam_policy_document" "apply" {
  source_policy_documents = [data.aws_iam_policy_document.build_common.json]

  # infra/main/ creates roles named litepress-* with inline policies.
  statement {
    sid = "ManageAppRoles"
    actions = [
      "iam:CreateRole",
      "iam:DeleteRole",
      "iam:GetRole",
      "iam:UpdateRole",
      "iam:UpdateAssumeRolePolicy",
      "iam:TagRole",
      "iam:UntagRole",
      "iam:PutRolePolicy",
      "iam:GetRolePolicy",
      "iam:DeleteRolePolicy",
      "iam:ListRolePolicies",
      "iam:ListAttachedRolePolicies",
      "iam:ListInstanceProfilesForRole",
      "iam:PassRole",
    ]
    resources = ["arn:aws:iam::${local.account_id}:role/litepress-*"]
  }

  # The pipeline must never change itself: its roles, its pipeline, its
  # builds, its artifacts, the GitHub connection, the state bucket, or the
  # state key. An explicit deny wins over every allow above.
  statement {
    sid       = "DenyOwnRoles"
    effect    = "Deny"
    actions   = ["iam:*"]
    resources = ["arn:aws:iam::${local.account_id}:role/litepress-infra-*"]
  }

  statement {
    sid     = "DenyOwnPipeline"
    effect  = "Deny"
    actions = ["codepipeline:*", "codebuild:*"]
    resources = [
      aws_codepipeline.infra.arn,
      "arn:aws:codebuild:${var.region}:${local.account_id}:project/litepress-infra-*",
    ]
  }

  # The connection may be used (passed to the app pipeline) and read, but
  # never changed or deleted.
  statement {
    sid    = "DenyConnectionChanges"
    effect = "Deny"
    not_actions = [
      "codestar-connections:PassConnection",
      "codestar-connections:GetConnection",
      "codestar-connections:ListTagsForResource",
      "codeconnections:PassConnection",
      "codeconnections:GetConnection",
      "codeconnections:ListTagsForResource",
    ]
    resources = [aws_codestarconnections_connection.github.arn]
  }

  statement {
    sid    = "DenyStateAndArtifactBuckets"
    effect = "Deny"
    actions = [
      "s3:DeleteBucket",
      "s3:PutBucket*",
      "s3:DeleteBucket*",
      "s3:PutLifecycleConfiguration",
      "s3:PutEncryptionConfiguration",
    ]
    resources = [
      "arn:aws:s3:::${local.state_bucket}",
      aws_s3_bucket.artifacts.arn,
    ]
  }

  statement {
    sid    = "DenyStateKeyAdmin"
    effect = "Deny"
    actions = [
      "kms:ScheduleKeyDeletion",
      "kms:DisableKey",
      "kms:PutKeyPolicy",
      "kms:CreateGrant",
      "kms:DeleteAlias",
      "kms:UpdateAlias",
    ]
    resources = [data.aws_kms_alias.state.target_key_arn]
  }
}

resource "aws_iam_role_policy" "apply" {
  name   = "litepress-infra-apply"
  role   = aws_iam_role.apply.id
  policy = data.aws_iam_policy_document.apply.json
}

# ---------------------------------------------------------------------------
# CodeBuild projects
# ---------------------------------------------------------------------------

resource "aws_codebuild_project" "plan" {
  name          = "litepress-infra-plan"
  service_role  = aws_iam_role.plan.arn
  build_timeout = 30 # minutes

  source {
    type = "CODEPIPELINE"
    buildspec = yamlencode({
      version = "0.2"
      phases = {
        install = { commands = local.install_tofu }
        build = {
          commands = [
            "cd infra/main",
            "tofu init -input=false",
            # -refresh=false: refreshing would re-read every secret value
            # (GetSecretValue), which the read-only plan role must not do.
            # Changes made by hand in the console show up only in a plan
            # run from the laptop.
            "tofu plan -input=false -refresh=false -out=main.tfplan",
          ]
        }
      }
      # The plan and the provider versions it was made with go to Apply.
      artifacts = {
        "base-directory" = "infra/main"
        files            = ["main.tfplan", ".terraform.lock.hcl"]
      }
    })
  }

  artifacts {
    type = "CODEPIPELINE"
  }

  environment {
    type         = "LINUX_CONTAINER"
    compute_type = "BUILD_GENERAL1_SMALL"
    image        = "aws/codebuild/amazonlinux-x86_64-standard:5.0"

    environment_variable {
      name  = "TF_VAR_alert_email"
      value = var.alert_email
    }
  }

  logs_config {
    cloudwatch_logs {
      group_name = aws_cloudwatch_log_group.builds.name
    }
  }
}

resource "aws_codebuild_project" "apply" {
  name          = "litepress-infra-apply"
  service_role  = aws_iam_role.apply.arn
  build_timeout = 60 # minutes; RDS alone can take 15

  source {
    type = "CODEPIPELINE"
    buildspec = yamlencode({
      version = "0.2"
      phases = {
        install = { commands = local.install_tofu }
        build = {
          commands = [
            "cp \"$CODEBUILD_SRC_DIR_plan/main.tfplan\" \"$CODEBUILD_SRC_DIR_plan/.terraform.lock.hcl\" infra/main/",
            "cd infra/main",
            "tofu init -input=false",
            "tofu apply -input=false main.tfplan",
          ]
        }
      }
    })
  }

  artifacts {
    type = "CODEPIPELINE"
  }

  environment {
    type         = "LINUX_CONTAINER"
    compute_type = "BUILD_GENERAL1_SMALL"
    image        = "aws/codebuild/amazonlinux-x86_64-standard:5.0"
  }

  logs_config {
    cloudwatch_logs {
      group_name = aws_cloudwatch_log_group.builds.name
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
  name               = "litepress-infra-pipeline"
  assume_role_policy = data.aws_iam_policy_document.codepipeline_assume.json
}

data "aws_iam_policy_document" "codepipeline" {
  statement {
    sid       = "GitHub"
    actions   = ["codestar-connections:UseConnection", "codeconnections:UseConnection"]
    resources = [aws_codestarconnections_connection.github.arn]
  }

  statement {
    sid       = "Artifacts"
    actions   = ["s3:GetObject", "s3:GetObjectVersion", "s3:PutObject", "s3:GetBucketVersioning"]
    resources = [aws_s3_bucket.artifacts.arn, "${aws_s3_bucket.artifacts.arn}/*"]
  }

  statement {
    sid       = "Builds"
    actions   = ["codebuild:StartBuild", "codebuild:BatchGetBuilds"]
    resources = [aws_codebuild_project.plan.arn, aws_codebuild_project.apply.arn]
  }
}

resource "aws_iam_role_policy" "codepipeline" {
  name   = "litepress-infra-pipeline"
  role   = aws_iam_role.codepipeline.id
  policy = data.aws_iam_policy_document.codepipeline.json
}

resource "aws_codepipeline" "infra" {
  name          = local.pipeline_name
  pipeline_type = "V2"
  role_arn      = aws_iam_role.codepipeline.arn

  artifact_store {
    type     = "S3"
    location = aws_s3_bucket.artifacts.bucket
  }

  # Start only when files under infra/main/ change on the branch.
  trigger {
    provider_type = "CodeStarSourceConnection"

    git_configuration {
      source_action_name = "GitHub"

      push {
        branches {
          includes = [var.github_branch]
        }
        file_paths {
          includes = ["infra/main/**"]
        }
      }
    }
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
        ConnectionArn    = aws_codestarconnections_connection.github.arn
        FullRepositoryId = var.github_repository
        BranchName       = var.github_branch
      }
    }
  }

  stage {
    name = "Plan"

    action {
      name             = "Plan"
      category         = "Build"
      owner            = "AWS"
      provider         = "CodeBuild"
      version          = "1"
      input_artifacts  = ["source"]
      output_artifacts = ["plan"]

      configuration = {
        ProjectName = aws_codebuild_project.plan.name
      }
    }
  }

  stage {
    name = "Approval"

    action {
      name     = "ReviewPlan"
      category = "Approval"
      owner    = "AWS"
      provider = "Manual"
      version  = "1"

      configuration = {
        CustomData = "Read the plan in the Plan build log (CodeBuild project litepress-infra-plan) before approving."
      }
    }
  }

  stage {
    name = "Apply"

    action {
      name            = "Apply"
      category        = "Build"
      owner           = "AWS"
      provider        = "CodeBuild"
      version         = "1"
      input_artifacts = ["source", "plan"]

      configuration = {
        ProjectName   = aws_codebuild_project.apply.name
        PrimarySource = "source"
      }
    }
  }
}

output "github_connection_arn" {
  description = "ARN of the GitHub connection; approve it once in the AWS console."
  value       = aws_codestarconnections_connection.github.arn
}
