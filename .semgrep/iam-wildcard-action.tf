data "aws_iam_policy_document" "bad" {
  statement {
    sid = "Everything"
    # ruleid: iam-wildcard-action
    actions   = ["*"]
    resources = ["*"]
  }

  statement {
    effect = "Allow"
    # ruleid: iam-wildcard-action
    actions   = ["s3:GetObject", "iam:*"]
    resources = ["*"]
  }

  statement {
    # ruleid: iam-wildcard-action
    actions   = ["secretsmanager:Get*"]
    resources = ["arn:aws:secretsmanager:eu-central-1:123456789012:secret:app-*"]
  }
}

data "aws_iam_policy_document" "good" {
  statement {
    # ok: iam-wildcard-action
    actions   = ["secretsmanager:GetSecretValue"]
    resources = ["arn:aws:secretsmanager:eu-central-1:123456789012:secret:app-*"]
  }

  statement {
    effect = "Deny"
    # ok: iam-wildcard-action
    actions   = ["iam:*"]
    resources = ["*"]
  }
}
