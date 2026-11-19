# Database: Amazon RDS for PostgreSQL in the private subnets. It is not
# reachable from the internet; the rule that admits the app containers is in
# ecs.tf. AWS generates the master password and keeps it in Secrets Manager,
# so the password never appears in this code or in the OpenTofu state.
# PostgreSQL 15 and later on RDS refuse connections without TLS by default
# (the rds.force_ssl parameter is on).

resource "aws_security_group" "db" {
  name        = "litepress-db"
  description = "Database: PostgreSQL from the app containers only"
  vpc_id      = aws_vpc.main.id
}

# The private subnets the database may be placed in.
resource "aws_db_subnet_group" "main" {
  name       = "litepress"
  subnet_ids = aws_subnet.private[*].id
}

resource "aws_db_instance" "main" {
  identifier     = "litepress"
  engine         = "postgres"
  engine_version = "17"
  instance_class = "db.t4g.micro"

  allocated_storage = 20
  storage_type      = "gp3"
  storage_encrypted = true

  # The names match config/database.yml (production).
  db_name                     = "oauth_lab_production"
  username                    = "oauth_lab"
  manage_master_user_password = true

  db_subnet_group_name   = aws_db_subnet_group.main.name
  vpc_security_group_ids = [aws_security_group.db.id]
  publicly_accessible    = false
  multi_az               = false

  # Daily backups, kept for 7 days. AWS applies minor PostgreSQL updates
  # on its own.
  backup_retention_period    = 7
  auto_minor_version_upgrade = true
  copy_tags_to_snapshot      = true

  # For now tofu destroy deletes the database without a final snapshot.
  deletion_protection = false
  skip_final_snapshot = true
}

output "db_master_secret_arn" {
  description = "ARN of the Secrets Manager secret that holds the database master password."
  value       = aws_db_instance.main.master_user_secret[0].secret_arn
}
