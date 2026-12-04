# Network: a VPC in two availability zones, with three kinds of subnet:
# - public: the load balancer and the two NAT gateways;
# - app (private): the app containers, which have no public address and reach
#   the internet (ECR, Secrets Manager, CloudWatch, imported URLs) only
#   outbound, through the NAT gateway in their own zone;
# - database (private): the database, with no route to or from the internet.

data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  azs = slice(data.aws_availability_zones.available.names, 0, 2)
}

resource "aws_vpc" "main" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = { Name = "litepress" }
}

# The default security group of a VPC allows all traffic between its members.
# Taking it under management with no rules makes it deny everything, so nothing
# can use it by accident.
resource "aws_default_security_group" "default" {
  vpc_id = aws_vpc.main.id
}

# Public subnets: 10.0.0.0/24 and 10.0.1.0/24 (load balancer, NAT gateways).
resource "aws_subnet" "public" {
  count             = 2
  vpc_id            = aws_vpc.main.id
  cidr_block        = cidrsubnet(aws_vpc.main.cidr_block, 8, count.index)
  availability_zone = local.azs[count.index]

  tags = { Name = "litepress-public-${count.index + 1}" }
}

# Private subnets: 10.0.10.0/24 and 10.0.11.0/24 (database only).
resource "aws_subnet" "private" {
  count             = 2
  vpc_id            = aws_vpc.main.id
  cidr_block        = cidrsubnet(aws_vpc.main.cidr_block, 8, count.index + 10)
  availability_zone = local.azs[count.index]

  tags = { Name = "litepress-private-${count.index + 1}" }
}

# The internet gateway connects the public subnets to the internet.
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = { Name = "litepress" }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = { Name = "litepress-public" }
}

resource "aws_route_table_association" "public" {
  count          = 2
  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

# The private route table has no internet route, only the VPC-internal one
# that AWS adds automatically.
resource "aws_route_table" "private" {
  vpc_id = aws_vpc.main.id

  tags = { Name = "litepress-private" }
}

resource "aws_route_table_association" "private" {
  count          = 2
  subnet_id      = aws_subnet.private[count.index].id
  route_table_id = aws_route_table.private.id
}

# App subnets: 10.0.20.0/24 and 10.0.21.0/24 (app containers, no public address).
resource "aws_subnet" "app" {
  count             = 2
  vpc_id            = aws_vpc.main.id
  cidr_block        = cidrsubnet(aws_vpc.main.cidr_block, 8, count.index + 20)
  availability_zone = local.azs[count.index]

  tags = { Name = "litepress-app-${count.index + 1}" }
}

# One NAT gateway per zone, each with a fixed public address (Elastic IP), so
# the app in one zone keeps working if the other zone fails.
resource "aws_eip" "nat" {
  count  = 2
  domain = "vpc"

  tags = { Name = "litepress-nat-${count.index + 1}" }
}

resource "aws_nat_gateway" "main" {
  count         = 2
  allocation_id = aws_eip.nat[count.index].id
  subnet_id     = aws_subnet.public[count.index].id

  tags = { Name = "litepress-${count.index + 1}" }

  depends_on = [aws_internet_gateway.main]
}

# Each app subnet sends its internet traffic to the NAT gateway in its zone.
# The NAT gateway lets the containers connect out, but nobody can connect in.
resource "aws_route_table" "app" {
  count  = 2
  vpc_id = aws_vpc.main.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.main[count.index].id
  }

  tags = { Name = "litepress-app-${count.index + 1}" }
}

resource "aws_route_table_association" "app" {
  count          = 2
  subnet_id      = aws_subnet.app[count.index].id
  route_table_id = aws_route_table.app[count.index].id
}
