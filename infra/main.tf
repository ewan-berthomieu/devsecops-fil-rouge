provider "aws" {
  region = "us-east-1"
}

resource "aws_security_group" "web" {
  name        = "cantine-web"
  description = "Security group for Cantine web application"

  ingress {
    description = "API Cantine HTTP"
    from_port   = 5000
    to_port     = 5000
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  #checkov:skip=CKV_AWS_382:Egress HTTPS requis vers les services AWS (SSM, Secrets Manager, S3) et mises a jour
  egress {
    description = "HTTPS egress"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_iam_role" "web" {
  name = "cantine-web"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.web.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_secretsmanager_secret" "payment_api_key" {
  #checkov:skip=CKV_AWS_149:Chiffrement par cle AWS par defaut suffisant pour ce projet ecole (revue 2027-06-01)
  #checkov:skip=CKV2_AWS_57:Rotation automatique non requise en projet ecole (revue 2027-06-01)
  name                    = "cantine/payment-api-key"
  recovery_window_in_days = 7
}

resource "aws_iam_role_policy" "web" {
  name = "cantine-web"
  role = aws_iam_role.web.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject"]
        Resource = "${aws_s3_bucket.menus.arn}/*"
      },
      {
        Effect   = "Allow"
        Action   = ["secretsmanager:GetSecretValue"]
        Resource = aws_secretsmanager_secret.payment_api_key.arn
      }
    ]
  })
}

resource "aws_iam_instance_profile" "web" {
  name = "cantine-web"
  role = aws_iam_role.web.name
}

resource "aws_instance" "web" {
  #checkov:skip=CKV_AWS_126:Monitoring detaille non requis en environnement ecole (revue 2027-06-01)
  #checkov:skip=CKV_AWS_135:EBS optimization non requise sur t3.micro en projet ecole (revue 2027-06-01)
  ami                    = "ami-0123456789abcdef0"
  instance_type          = "t3.micro"
  vpc_security_group_ids = [aws_security_group.web.id]
  iam_instance_profile   = aws_iam_instance_profile.web.name

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  root_block_device {
    encrypted = true
  }

  user_data = <<-EOF
    #!/bin/bash
    PAYMENT_API_KEY=$(aws secretsmanager get-secret-value --secret-id cantine/payment-api-key --query SecretString --output text)
    docker run -d -p 5000:5000 -e PAYMENT_API_KEY="$PAYMENT_API_KEY" ghcr.io/ewan-berthomieu/cantine:latest
  EOF
}

resource "aws_s3_bucket" "menus" {
  #checkov:skip=CKV_AWS_18:Access logging S3 non active en projet ecole (revue 2027-06-01)
  #checkov:skip=CKV_AWS_144:Replication cross-region non requise en projet ecole (revue 2027-06-01)
  #checkov:skip=CKV_AWS_145:Chiffrement AES256 suffisant sans cle KMS dediee en projet ecole (revue 2027-06-01)
  #checkov:skip=CKV2_AWS_61:Lifecycle configuration non requise pour quelques menus statiques (revue 2027-06-01)
  #checkov:skip=CKV2_AWS_62:Event notifications non requises en projet ecole (revue 2027-06-01)
  bucket = "cantine-menus-esgi"
}

resource "aws_s3_bucket_public_access_block" "menus" {
  bucket                  = aws_s3_bucket.menus.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "menus" {
  bucket = aws_s3_bucket.menus.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "menus" {
  #checkov:skip=CKV_AWS_145:Chiffrement AES256 suffisant sans cle KMS dediee en projet ecole (revue 2027-06-01)
  bucket = aws_s3_bucket.menus.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}
