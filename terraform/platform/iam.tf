data "aws_iam_policy_document" "ecs_tasks_trust" {
  statement {
    sid     = "EcsTasksAssumeRole"
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }
  }
}

# The ECS task execution role pulls the image from ECR and writes container
# logs to CloudWatch. The trust policy is intentionally left unqualified:
# ECS task execution does not populate aws:SourceArn/aws:SourceAccount for
# this assume-role call, so adding those conditions breaks task startup.
resource "aws_iam_role" "execution" {
  name                 = var.execution_role_name
  description          = "Execution role for ${var.project_name} ECS tasks."
  assume_role_policy   = data.aws_iam_policy_document.ecs_tasks_trust.json
  max_session_duration = 3600
}

resource "aws_iam_role_policy_attachment" "execution" {
  role       = aws_iam_role.execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}
