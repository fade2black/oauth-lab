# Image registry: Amazon ECR (Elastic Container Registry) holds the app's
# Docker images. CodeBuild pushes them here, and ECS pulls them from here.

resource "aws_ecr_repository" "app" {
  name = "litepress"

  # A tag, once pushed, always points at the same image; nobody can
  # replace an image behind an existing tag.
  image_tag_mutability = "IMMUTABLE"

  # ECR scans every pushed image for known vulnerabilities in its
  # operating-system packages.
  image_scanning_configuration {
    scan_on_push = true
  }

  # Lets tofu destroy delete the repository even when it holds images.
  force_delete = true
}

# ECR deletes untagged images after a day and keeps only the 10 newest
# tagged images.
resource "aws_ecr_lifecycle_policy" "app" {
  repository = aws_ecr_repository.app.name

  policy = jsonencode({
    rules = [
      {
        rulePriority = 1
        description  = "Delete untagged images after 1 day"
        selection = {
          tagStatus   = "untagged"
          countType   = "sinceImagePushed"
          countUnit   = "days"
          countNumber = 1
        }
        action = { type = "expire" }
      },
      {
        rulePriority = 2
        description  = "Keep only the 10 newest images"
        selection = {
          tagStatus   = "any"
          countType   = "imageCountMoreThan"
          countNumber = 10
        }
        action = { type = "expire" }
      },
    ]
  })
}

output "ecr_repository_url" {
  description = "URL of the ECR repository for the app image."
  value       = aws_ecr_repository.app.repository_url
}
