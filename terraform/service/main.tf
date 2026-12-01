provider "aws" {
  region = var.aws_region

  default_tags {
    tags = local.service_tags
  }
}

data "aws_ecs_cluster" "target" {
  cluster_name = var.cluster_name
}

locals {
  base_tags = {
    Service      = var.service_name
    Environment  = var.environment
    DeploymentId = var.deployment_id
    ManagedBy    = "terraform"
    DeployedBy   = "github-actions"
  }

  service_tags = merge(
    local.base_tags,
    var.branch != "" ? { Branch = var.branch } : {},
    var.tags,
  )
}

resource "aws_cloudwatch_log_group" "service" {
  name              = "/ecs/${var.service_name}/${var.environment}/${var.deployment_id}"
  retention_in_days = var.log_retention_days
}

resource "aws_lb_target_group" "service" {
  name        = var.name_prefix
  port        = var.container_port
  protocol    = "HTTP"
  target_type = "ip"
  vpc_id      = var.vpc_id

  health_check {
    enabled             = true
    path                = var.health_check_path
    matcher             = "200"
    interval            = 30
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }

  deregistration_delay = var.deregistration_delay
}

resource "aws_lb_listener_rule" "service" {
  listener_arn = var.listener_arn
  priority     = var.listener_rule_priority

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.service.arn
  }

  condition {
    path_pattern {
      values = [var.path_pattern]
    }
  }
}

resource "aws_ecs_task_definition" "service" {
  family                   = var.name_prefix
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = var.cpu
  memory                   = var.memory
  execution_role_arn       = var.execution_role_arn

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = var.cpu_architecture
  }

  container_definitions = jsonencode([{
    name      = var.service_name
    image     = var.image_uri
    essential = true

    portMappings = [{
      containerPort = var.container_port
      hostPort      = var.container_port
      protocol      = "tcp"
    }]

    environment = [
      {
        name  = "SERVICE_NAME"
        value = var.service_name
      },
      {
        # The ALB forwards the full path, so the app strips its own prefix.
        name  = "BASE_PATH"
        value = trimsuffix(var.path_pattern, "/*")
      },
    ]

    logConfiguration = {
      logDriver = "awslogs"
      options = {
        "awslogs-group"         = aws_cloudwatch_log_group.service.name
        "awslogs-region"        = var.aws_region
        "awslogs-stream-prefix" = "app"
      }
    }
  }])
}

resource "aws_ecs_service" "service" {
  name                               = var.name_prefix
  cluster                            = data.aws_ecs_cluster.target.arn
  task_definition                    = aws_ecs_task_definition.service.arn
  desired_count                      = var.desired_count
  scheduling_strategy                = "REPLICA"
  health_check_grace_period_seconds  = 60
  wait_for_steady_state              = true
  propagate_tags                     = "SERVICE"
  deployment_minimum_healthy_percent = 100
  deployment_maximum_percent         = 200

  capacity_provider_strategy {
    capacity_provider = var.capacity_provider
    weight            = 1
  }

  network_configuration {
    subnets          = var.public_subnet_ids
    security_groups  = [var.task_security_group_id]
    assign_public_ip = var.assign_public_ip
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.service.arn
    container_name   = var.service_name
    container_port   = var.container_port
  }

  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  depends_on = [aws_lb_listener_rule.service]
}
