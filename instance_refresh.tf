locals {
  # [minute, hour, day-of-month month day-of-week year] of var.instance_refresh_schedule.
  instance_refresh_cron = var.instance_refresh_schedule == null ? null : regex(
    "^cron\\(([0-9]+) ([0-9]+) (.+)\\)$",
    var.instance_refresh_schedule,
  )
  # Minute of the day at which each group's refresh starts. The AZs take turns, in name order.
  instance_refresh_start_minutes = local.instance_refresh_cron == null ? {} : {
    for index, key in keys(local.nat_groups) : key => (
      tonumber(local.instance_refresh_cron[1]) * 60 + tonumber(local.instance_refresh_cron[0]) +
      index * var.instance_refresh_az_offset_minutes
    )
  }
}

# Replaces each instance on a schedule. The launch template resolves the AMI from SSM at
# launch, so the replacement boots the current AL2023 release. The refresh uses the ASG's
# instance maintenance policy, so it launches the replacement before it terminates the old
# instance, and the lifecycle hooks move the routes only once the replacement is ready.
resource "aws_scheduler_schedule" "instance_refresh" {
  for_each = local.instance_refresh_start_minutes

  name        = "${local.nat_groups[each.key].asg_name}-refresh"
  description = "Replace the NAT instance in ${local.nat_groups[each.key].asg_name} with one on the current AMI."

  schedule_expression          = format("cron(%d %d %s)", each.value % 60, floor(each.value / 60), local.instance_refresh_cron[2])
  schedule_expression_timezone = var.instance_refresh_schedule_timezone

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = "arn:aws:scheduler:::aws-sdk:autoscaling:startInstanceRefresh"
    role_arn = aws_iam_role.instance_refresh[0].arn

    # No skip matching or desired configuration: AWS refuses both when the launch template
    # takes its AMI from an SSM parameter.
    input = jsonencode({
      AutoScalingGroupName = aws_autoscaling_group.nat[each.key].name
      Strategy             = "Rolling"
    })

    # A refresh that cannot start soon after its slot could overlap the next AZ's, so it waits
    # for the next slot instead. If a refresh is already in progress, the call fails with
    # InstanceRefreshInProgress, and the running refresh replaces the instance anyway.
    retry_policy {
      maximum_event_age_in_seconds = 900
      maximum_retry_attempts       = 2
    }
  }

  lifecycle {
    precondition {
      condition     = length("${local.nat_groups[each.key].asg_name}-refresh") <= 64
      error_message = "The schedule name ${local.nat_groups[each.key].asg_name}-refresh is longer than 64 characters. Use a shorter name."
    }

    precondition {
      condition     = each.value < 24 * 60
      error_message = "The scheduled instance refresh of ${each.key} would start after midnight, on a different day from instance_refresh_schedule. Start the schedule earlier or lower instance_refresh_az_offset_minutes."
    }
  }
}

resource "aws_iam_role" "instance_refresh" {
  count = var.instance_refresh_schedule == null ? 0 : 1

  name = "${local.name}-refresh-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "scheduler.amazonaws.com"
        }
        # Scheduler gives the schedule group, not the schedule, as the source ARN.
        Condition = {
          StringEquals = {
            "aws:SourceAccount" = data.aws_caller_identity.this.account_id
            "aws:SourceArn"     = "arn:aws:scheduler:${data.aws_region.current.region}:${data.aws_caller_identity.this.account_id}:schedule-group/default"
          }
        }
      },
    ]
  })
}

resource "aws_iam_role_policy" "instance_refresh" {
  count = var.instance_refresh_schedule == null ? 0 : 1

  name   = "${local.name}-refresh-policy"
  role   = aws_iam_role.instance_refresh[0].id
  policy = data.aws_iam_policy_document.instance_refresh.json
}

data "aws_iam_policy_document" "instance_refresh" {
  statement {
    sid       = "StartInstanceRefresh"
    actions   = ["autoscaling:StartInstanceRefresh"]
    resources = local.asg_arns
  }

  # Anyone who uses a launch template with an SSM parameter needs to read the parameter.
  statement {
    sid       = "ResolveAmiParameter"
    actions   = ["ssm:GetParameters"]
    resources = ["arn:aws:ssm:${data.aws_region.current.region}::parameter${local.ami_ssm_parameter}"]
  }
}
